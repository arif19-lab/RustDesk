// Local Panic Engine — ported from PanicButton project (Windows only)
// 3 states: 0 = Normal, 1 = Trap Locked, 2 = Safe Working
// Triggered by Alt key (alone) — full behaviour match with panic-button project.

use winapi::um::winuser::{
    SetWindowsHookExA, UnhookWindowsHookEx, CallNextHookEx,
    VK_MENU, VK_LMENU, VK_RMENU, VK_TAB, VK_ESCAPE, VK_DELETE,
    WH_KEYBOARD_LL, WH_MOUSE_LL, WM_KEYDOWN, WM_SYSKEYDOWN,
    INPUT, INPUT_KEYBOARD, KEYEVENTF_KEYUP, SendInput,
    keybd_event, VK_LWIN, VK_RWIN, VK_CONTROL, VK_LCONTROL, VK_RCONTROL, VK_F4,
    GetMessageA, TranslateMessage, DispatchMessageA, MSG,
    VK_VOLUME_MUTE, LLKHF_INJECTED,
    WM_LBUTTONDOWN, WM_RBUTTONDOWN, WM_MBUTTONDOWN,
};
use winapi::shared::minwindef::{LPARAM, LRESULT, WPARAM};
use winapi::shared::windef::HHOOK;
use winapi::um::winnt::{HANDLE, PROCESS_SUSPEND_RESUME};
use winapi::shared::ntdef::NULL;
use winapi::um::libloaderapi::GetModuleHandleA;
use winapi::um::processthreadsapi::{
    CreateProcessA, OpenProcess, PROCESS_INFORMATION, STARTUPINFOA, TerminateProcess,
};
use winapi::um::tlhelp32::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
    TH32CS_SNAPPROCESS,
};
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::Mutex;
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};
use std::ptr::null_mut;

// 3-state machine: 0 = Normal, 1 = Trap Locked, 2 = Safe Working
static PANIC_STATE: AtomicI32 = AtomicI32::new(0);
static LAST_PANIC_TIME: AtomicI32 = AtomicI32::new(0);

// Thread-safe handle storage using isize
static SUSPENDED_PROCS: Mutex<Vec<isize>> = Mutex::new(Vec::new());
static DECOY_PROCESS: Mutex<Option<isize>> = Mutex::new(None);

static mut H_KEYBOARD_HOOK: HHOOK = null_mut();
static mut H_MOUSE_HOOK: HHOOK = null_mut();

unsafe extern "system" fn keyboard_proc(
    n_code: i32,
    w_param: WPARAM,
    l_param: LPARAM,
) -> LRESULT {
    if n_code >= 0 {
        let kb = &*(l_param as *const winapi::um::winuser::KBDLLHOOKSTRUCT);

        // Allow injected keys (SendInput) so virtual desktop keys work
        if (kb.flags & LLKHF_INJECTED) != 0 {
            return CallNextHookEx(null_mut(), n_code, w_param, l_param);
        }

        // Allow Alt keys to pass through so hotkey listener can advance states
        if kb.vkCode == VK_MENU as u32
            || kb.vkCode == VK_LMENU as u32
            || kb.vkCode == VK_RMENU as u32
        {
            return CallNextHookEx(null_mut(), n_code, w_param, l_param);
        }

        // State 1: Intruder trap! Block everything and sound alarm
        if PANIC_STATE.load(Ordering::Relaxed) == 1 {
            if w_param as u32 == WM_KEYDOWN || w_param as u32 == WM_SYSKEYDOWN {
                trigger_alarm();
            }
            return 1; // Block key
        }
    }
    CallNextHookEx(null_mut(), n_code, w_param, l_param)
}

unsafe extern "system" fn mouse_proc(
    n_code: i32,
    w_param: WPARAM,
    l_param: LPARAM,
) -> LRESULT {
    if n_code >= 0 && PANIC_STATE.load(Ordering::Relaxed) == 1 {
        if w_param as u32 == WM_LBUTTONDOWN
            || w_param as u32 == WM_RBUTTONDOWN
            || w_param as u32 == WM_MBUTTONDOWN
        {
            trigger_alarm();
        }
        return 1; // Block mouse in State 1
    }
    CallNextHookEx(null_mut(), n_code, w_param, l_param)
}

fn suspend_process_by_name(name: &str) {
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snapshot == NULL || snapshot == !0 as _ {
            return;
        }
        let mut entry: PROCESSENTRY32W = std::mem::zeroed();
        entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;

        if Process32FirstW(snapshot, &mut entry) != 0 {
            loop {
                let exe_name = String::from_utf16_lossy(&entry.szExeFile);
                if exe_name.trim_end_matches('\0').eq_ignore_ascii_case(name) {
                    let pid = entry.th32ProcessID;
                    let h_proc = OpenProcess(PROCESS_SUSPEND_RESUME, 0, pid);
                    if !h_proc.is_null() {
                        let ntdll = GetModuleHandleA("ntdll.dll\0".as_ptr() as *const i8);
                        if !ntdll.is_null() {
                            type NtSuspendProcess = extern "system" fn(HANDLE) -> i32;
                            let suspend: Option<NtSuspendProcess> =
                                std::mem::transmute(winapi::um::libloaderapi::GetProcAddress(
                                    ntdll,
                                    "NtSuspendProcess\0".as_ptr() as *const i8,
                                ));
                            if let Some(s) = suspend {
                                s(h_proc);
                                if let Ok(mut procs) = SUSPENDED_PROCS.lock() {
                                    procs.push(h_proc as isize);
                                }
                            } else {
                                winapi::um::handleapi::CloseHandle(h_proc);
                            }
                        } else {
                            winapi::um::handleapi::CloseHandle(h_proc);
                        }
                    }
                }
                if Process32NextW(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        winapi::um::handleapi::CloseHandle(snapshot);
    }
}

fn resume_suspended_processes() {
    unsafe {
        if let Ok(mut procs) = SUSPENDED_PROCS.lock() {
            let ntdll = GetModuleHandleA("ntdll.dll\0".as_ptr() as *const i8);
            let resume: Option<extern "system" fn(HANDLE) -> i32> = if !ntdll.is_null() {
                std::mem::transmute(winapi::um::libloaderapi::GetProcAddress(
                    ntdll,
                    "NtResumeProcess\0".as_ptr() as *const i8,
                ))
            } else {
                None
            };

            for &h_raw in procs.iter() {
                let h_proc = h_raw as HANDLE;
                if let Some(r) = resume {
                    r(h_proc);
                }
                winapi::um::handleapi::CloseHandle(h_proc);
            }
            procs.clear();
        }
    }
}

fn launch_decoy() {
    unsafe {
        let mut notepad_cmd = *b"notepad.exe\0";
        let mut si: STARTUPINFOA = std::mem::zeroed();
        si.cb = std::mem::size_of::<STARTUPINFOA>() as u32;
        si.dwFlags = 0x00000001; // STARTF_USESHOWWINDOW
        si.wShowWindow = 1; // SW_SHOWNORMAL
        let mut pi: PROCESS_INFORMATION = std::mem::zeroed();

        CreateProcessA(
            null_mut(),
            notepad_cmd.as_mut_ptr() as *mut i8,
            null_mut(),
            null_mut(),
            0,
            0,
            null_mut(),
            null_mut(),
            &mut si,
            &mut pi,
        );
        if !pi.hProcess.is_null() {
            if let Ok(mut decoy) = DECOY_PROCESS.lock() {
                *decoy = Some(pi.hProcess as isize);
            }
            winapi::um::handleapi::CloseHandle(pi.hThread);
        }
    }
}

fn kill_decoy() {
    unsafe {
        if let Ok(mut decoy) = DECOY_PROCESS.lock() {
            if let Some(h_raw) = decoy.take() {
                let h = h_raw as HANDLE;
                TerminateProcess(h, 0);
                winapi::um::handleapi::CloseHandle(h);
            }
        }
    }
}

unsafe fn trigger_state1() {
    PANIC_STATE.store(1, Ordering::Relaxed);

    // 1. Mute system audio (Volume Mute key)
    keybd_event(VK_VOLUME_MUTE as u8, 0, 0, 0);
    keybd_event(VK_VOLUME_MUTE as u8, 0, KEYEVENTF_KEYUP, 0);

    // 2. Suspend browsers (Chrome, Edge, Firefox, Brave, Opera)
    for proc in &["chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe"] {
        suspend_process_by_name(proc);
    }

    // 3. Switch to new virtual desktop: Win + Ctrl + D
    send_virtual_desktop_key(0x44); // 'D'

    // 4. Launch decoy (Notepad) on new desktop
    thread::sleep(std::time::Duration::from_millis(600));
    launch_decoy();
}

unsafe fn enter_state2() {
    // Stop alarm, restore volume (toggle mute again)
    keybd_event(VK_VOLUME_MUTE as u8, 0, 0, 0);
    keybd_event(VK_VOLUME_MUTE as u8, 0, KEYEVENTF_KEYUP, 0);

    PANIC_STATE.store(2, Ordering::Relaxed);
}

unsafe fn restore_state() {
    // 1. Kill decoy process before destroying virtual desktop so it doesn't spill onto Desktop 1
    kill_decoy();

    // 2. Thaw / resume all suspended browsers
    resume_suspended_processes();

    // 3. Switch back to original desktop: Win + Ctrl + F4
    send_virtual_desktop_key(VK_F4 as u16);

    // 4. Restore volume mute toggle
    keybd_event(VK_VOLUME_MUTE as u8, 0, 0, 0);
    keybd_event(VK_VOLUME_MUTE as u8, 0, KEYEVENTF_KEYUP, 0);

    PANIC_STATE.store(0, Ordering::Relaxed);
}

unsafe fn send_virtual_desktop_key(vk: u16) {
    // Release Alt first
    let mut release = [INPUT {
        type_: INPUT_KEYBOARD,
        u: unsafe { std::mem::zeroed() },
    }; 1];
    release[0].u.ki_mut().wVk = VK_MENU as u16;
    release[0].u.ki_mut().dwFlags = KEYEVENTF_KEYUP;
    SendInput(1, release.as_mut_ptr(), std::mem::size_of::<INPUT>() as i32);

    // Press Win + Ctrl + Key
    let mut inputs = [INPUT {
        type_: INPUT_KEYBOARD,
        u: unsafe { std::mem::zeroed() },
    }; 3];
    inputs[0].u.ki_mut().wVk = VK_LWIN as u16;
    inputs[1].u.ki_mut().wVk = VK_CONTROL as u16;
    inputs[2].u.ki_mut().wVk = vk;
    SendInput(3, inputs.as_mut_ptr(), std::mem::size_of::<INPUT>() as i32);

    thread::sleep(std::time::Duration::from_millis(50));

    // Release Win + Ctrl + Key
    inputs[0].u.ki_mut().wVk = vk;
    inputs[0].u.ki_mut().dwFlags = KEYEVENTF_KEYUP;
    inputs[1].u.ki_mut().wVk = VK_CONTROL as u16;
    inputs[1].u.ki_mut().dwFlags = KEYEVENTF_KEYUP;
    inputs[2].u.ki_mut().wVk = VK_LWIN as u16;
    inputs[2].u.ki_mut().dwFlags = KEYEVENTF_KEYUP;
    SendInput(3, inputs.as_mut_ptr(), std::mem::size_of::<INPUT>() as i32);
}

unsafe fn trigger_alarm() {
    let _ = winapi::um::winuser::MessageBeep(0xFFFFFFFF);
}

pub fn trigger_panic() -> i32 {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_millis() as i32;
    if now - LAST_PANIC_TIME.load(Ordering::Relaxed) < 250 {
        return PANIC_STATE.load(Ordering::Relaxed);
    }
    LAST_PANIC_TIME.store(now, Ordering::Relaxed);

    let state = PANIC_STATE.load(Ordering::Relaxed);
    match state {
        0 => {
            unsafe { trigger_state1() };
            1
        }
        1 => {
            unsafe { enter_state2() };
            2
        }
        2 => {
            unsafe { restore_state() };
            0
        }
        _ => 0,
    }
}

pub fn get_panic_state() -> i32 {
    PANIC_STATE.load(Ordering::Relaxed)
}

fn hotkey_listener_loop() {
    loop {
        unsafe {
            let alt_down = (winapi::um::winuser::GetAsyncKeyState(VK_MENU) as u16 & 0x8000) != 0
                || (winapi::um::winuser::GetAsyncKeyState(VK_LMENU) as u16 & 0x8000) != 0
                || (winapi::um::winuser::GetAsyncKeyState(VK_RMENU) as u16 & 0x8000) != 0;

            if alt_down {
                let mut other_key_pressed = false;

                // Wait for user to RELEASE physical Alt key so Windows receives pure Win+Ctrl+D
                while (winapi::um::winuser::GetAsyncKeyState(VK_MENU) as u16 & 0x8000) != 0
                    || (winapi::um::winuser::GetAsyncKeyState(VK_LMENU) as u16 & 0x8000) != 0
                    || (winapi::um::winuser::GetAsyncKeyState(VK_RMENU) as u16 & 0x8000) != 0
                {
                    if (winapi::um::winuser::GetAsyncKeyState(VK_TAB) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_CONTROL) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_LCONTROL) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_RCONTROL) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_ESCAPE) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_DELETE) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_F4) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_LWIN) as u16 & 0x8000) != 0
                        || (winapi::um::winuser::GetAsyncKeyState(VK_RWIN) as u16 & 0x8000) != 0
                    {
                        other_key_pressed = true;
                    }
                    thread::sleep(std::time::Duration::from_millis(15));
                }

                if !other_key_pressed {
                    trigger_panic();
                }
            }
        }
        thread::sleep(std::time::Duration::from_millis(40));
    }
}

pub fn init_panic_hook() {
    // 1. Thread for Hotkey Listener (detects physical Alt alone)
    thread::spawn(|| {
        hotkey_listener_loop();
    });

    // 2. Thread for Low-Level Hooks (has active Win32 message pump)
    thread::spawn(|| {
        unsafe {
            let h_inst = GetModuleHandleA(null_mut());
            H_KEYBOARD_HOOK = SetWindowsHookExA(
                WH_KEYBOARD_LL,
                Some(keyboard_proc),
                h_inst,
                0,
            );
            H_MOUSE_HOOK = SetWindowsHookExA(
                WH_MOUSE_LL,
                Some(mouse_proc),
                h_inst,
                0,
            );

            let mut msg: MSG = std::mem::zeroed();
            while GetMessageA(&mut msg, null_mut(), 0, 0) != 0 {
                TranslateMessage(&msg);
                DispatchMessageA(&msg);
            }

            if !H_KEYBOARD_HOOK.is_null() {
                UnhookWindowsHookEx(H_KEYBOARD_HOOK);
            }
            if !H_MOUSE_HOOK.is_null() {
                UnhookWindowsHookEx(H_MOUSE_HOOK);
            }
        }
    });
}
