// =========================================================================
// PANIC ENGINE NATIVE DLL - 1:1 EXACT PORT FROM REFERENCE PANIC-BUTTON
// Features:
// - Hardware Silent Zero Volume (IAudioEndpointVolume without media events)
// - Real Virtual Desktop Switching via SendInput (Win + Ctrl + D / F4)
// - Suspend & Resume of Chrome, Edge, Firefox, Brave, Opera
// - High-Conviction Decoy Launcher (VS Code with isolated PANIC_NOTES.txt, Notepad fallback)
// - Low-Level Keyboard & Mouse Traps with 13 Rotating Alarms at 100% Volume
// - Clean Debounced Alt-Key Listener Thread
// =========================================================================

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <mmsystem.h>
#include <vector>
#include <string>

#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "uuid.lib")
#pragma comment(lib, "winmm.lib")

typedef LONG (NTAPI *NtSuspendProcess)(IN HANDLE ProcessHandle);
typedef LONG (NTAPI *NtResumeProcess)(IN HANDLE ProcessHandle);

static NtSuspendProcess pfnNtSuspendProcess = NULL;
static NtResumeProcess pfnNtResumeProcess = NULL;
static std::vector<HANDLE> g_suspendedHandles;

static HHOOK hKeyboardHook = NULL;
static HHOOK hMouseHook = NULL;
static int panicState = 0; // 0 = Normal, 1 = Trap Locked, 2 = Safe Working
static DWORD lastPanicTime = 0;
static PROCESS_INFORMATION g_piPanicApp = {0};
static float g_savedVolume = -1.0f;
static bool g_isHookRunning = false;
static DWORD g_hookThreadId = 0;

// --- AUDIO MANAGEMENT (Exact match with AudioManager.cpp) ---

static IAudioEndpointVolume* GetAudioEndpoint() {
    IMMDeviceEnumerator* pEnumerator = NULL;
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), NULL, CLSCTX_ALL, 
        __uuidof(IMMDeviceEnumerator), (void**)&pEnumerator);
    if (FAILED(hr)) return NULL;

    IMMDevice* pDevice = NULL;
    hr = pEnumerator->GetDefaultAudioEndpoint(eRender, eConsole, &pDevice);
    pEnumerator->Release();
    if (FAILED(hr)) return NULL;

    IAudioEndpointVolume* pVol = NULL;
    hr = pDevice->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, NULL, (void**)&pVol);
    pDevice->Release();
    if (FAILED(hr)) return NULL;

    return pVol;
}

static void SilentZeroVolume() {
    IAudioEndpointVolume* pVol = GetAudioEndpoint();
    if (!pVol) return;
    if (g_savedVolume < 0.0f) {
        pVol->GetMasterVolumeLevelScalar(&g_savedVolume);
    }
    pVol->SetMasterVolumeLevelScalar(0.0f, NULL);
    pVol->Release();
}

static void RestoreVolume() {
    IAudioEndpointVolume* pVol = GetAudioEndpoint();
    if (!pVol) return;
    if (g_savedVolume >= 0.0f) {
        pVol->SetMasterVolumeLevelScalar(g_savedVolume, NULL);
        g_savedVolume = -1.0f;
    }
    pVol->Release();
}

static void MaxSystemVolume() {
    IAudioEndpointVolume* pVol = GetAudioEndpoint();
    if (!pVol) return;
    pVol->SetMute(FALSE, NULL);
    pVol->SetMasterVolumeLevelScalar(1.0f, NULL);
    pVol->Release();
}

static void TriggerAlarm() {
    static DWORD lastTriggerTime = 0;
    DWORD currentTime = GetTickCount();
    
    if (currentTime - lastTriggerTime > 1000) {
        lastTriggerTime = currentTime;
        MaxSystemVolume();
    }
    
    static int clickCount = 1;

    std::string wavName = "\\alarm" + std::to_string(clickCount) + ".wav";
    
    char szPath[MAX_PATH];
    GetModuleFileNameA(NULL, szPath, MAX_PATH);
    std::string exeDir = szPath;
    exeDir = exeDir.substr(0, exeDir.find_last_of("\\/"));

    // 1. Primary: check inside this RustDesk app's own res/audio/ folder
    std::string wavPath = exeDir + "\\res\\audio" + wavName;

    // 2. Fallbacks
    if (GetFileAttributesA(wavPath.c_str()) == INVALID_FILE_ATTRIBUTES) {
        wavPath = exeDir + "\\data\\flutter_assets\\res\\audio" + wavName;
    }
    if (GetFileAttributesA(wavPath.c_str()) == INVALID_FILE_ATTRIBUTES) {
        wavPath = "C:\\ProgramData\\PanicButton" + wavName;
    }

    PlaySoundA(wavPath.c_str(), NULL, SND_FILENAME | SND_ASYNC | SND_NODEFAULT);

    clickCount++;
    if (clickCount > 13) {
        clickCount = 1;
    }
}

// --- VIRTUAL DESKTOP ENGINE (SendInput - Exact match with PanicEngine.cpp) ---

static void SendVirtualDesktopKey(WORD vkCode) {
    // Release Alt keys first
    INPUT releaseAlt[2] = {0};
    releaseAlt[0].type = INPUT_KEYBOARD; releaseAlt[0].ki.wVk = VK_MENU; releaseAlt[0].ki.dwFlags = KEYEVENTF_KEYUP;
    releaseAlt[1].type = INPUT_KEYBOARD; releaseAlt[1].ki.wVk = VK_LMENU; releaseAlt[1].ki.dwFlags = KEYEVENTF_KEYUP;
    SendInput(2, releaseAlt, sizeof(INPUT));
    Sleep(20);

    // Press Win + Ctrl + Key
    INPUT inputsDown[3] = {0};
    inputsDown[0].type = INPUT_KEYBOARD; inputsDown[0].ki.wVk = VK_LWIN;
    inputsDown[1].type = INPUT_KEYBOARD; inputsDown[1].ki.wVk = VK_LCONTROL;
    inputsDown[2].type = INPUT_KEYBOARD; inputsDown[2].ki.wVk = vkCode;
    SendInput(3, inputsDown, sizeof(INPUT));
    
    Sleep(50); // Hold time for Windows Shell recognition
    
    // Release Key + Ctrl + Win
    INPUT inputsUp[3] = {0};
    inputsUp[0].type = INPUT_KEYBOARD; inputsUp[0].ki.wVk = vkCode;      inputsUp[0].ki.dwFlags = KEYEVENTF_KEYUP;
    inputsUp[1].type = INPUT_KEYBOARD; inputsUp[1].ki.wVk = VK_LCONTROL; inputsUp[1].ki.dwFlags = KEYEVENTF_KEYUP;
    inputsUp[2].type = INPUT_KEYBOARD; inputsUp[2].ki.wVk = VK_LWIN;     inputsUp[2].ki.dwFlags = KEYEVENTF_KEYUP;
    SendInput(3, inputsUp, sizeof(INPUT));
}

// --- PROCESS SUSPEND / RESUME ---

static void SuspendAllBrowsers() {
    const char* candidateProcesses[] = { "chrome.exe", "msedge.exe", "brave.exe", "firefox.exe", "opera.exe" };
    HANDLE hSnapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (hSnapshot == INVALID_HANDLE_VALUE) return;

    PROCESSENTRY32 pe32;
    pe32.dwSize = sizeof(PROCESSENTRY32);

    if (Process32First(hSnapshot, &pe32)) {
        do {
            for (const char* proc : candidateProcesses) {
                if (_stricmp(pe32.szExeFile, proc) == 0) {
                    if (pfnNtSuspendProcess) {
                        HANDLE hProc = OpenProcess(PROCESS_SUSPEND_RESUME, FALSE, pe32.th32ProcessID);
                        if (hProc) {
                            pfnNtSuspendProcess(hProc);
                            g_suspendedHandles.push_back(hProc);
                        }
                    }
                    break;
                }
            }
        } while (Process32Next(hSnapshot, &pe32));
    }
    CloseHandle(hSnapshot);
}

static void ResumeAllBrowsers() {
    for (HANDLE hProc : g_suspendedHandles) {
        if (pfnNtResumeProcess) {
            pfnNtResumeProcess(hProc);
        }
        CloseHandle(hProc);
    }
    g_suspendedHandles.clear();
}

// --- LOW-LEVEL INTRUDER HOOKS ---

static void ExecutePanic();

static LRESULT CALLBACK KeyboardHookProc(int nCode, WPARAM wParam, LPARAM lParam) {
    if (nCode >= 0) {
        KBDLLHOOKSTRUCT *pKeyBoard = (KBDLLHOOKSTRUCT *)lParam;

        // Trigger Panic from Remote Mobile Key (VK_PAUSE = 0x13)
        if (pKeyBoard->vkCode == VK_PAUSE) {
            if (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN) {
                ExecutePanic();
            }
            return 1; // Swallow key completely
        }
        
        // Allow injected keys so virtual desktop shortcuts work
        if (pKeyBoard->flags & LLKHF_INJECTED) {
            return CallNextHookEx(hKeyboardHook, nCode, wParam, lParam);
        }

        // Allow Alt keys to pass through to advance Panic States!
        if (pKeyBoard->vkCode == VK_RMENU || pKeyBoard->vkCode == VK_LMENU || pKeyBoard->vkCode == VK_MENU) {
            return CallNextHookEx(hKeyboardHook, nCode, wParam, lParam);
        }

        // State 2: User works freely on fake desktop
        if (panicState == 2) {
            return CallNextHookEx(hKeyboardHook, nCode, wParam, lParam);
        }
        
        // State 1: Intruder detected! Alarm & block
        if (panicState == 1) {
            if (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN) {
                TriggerAlarm();
            }
            return 1; // Block key
        }
    }
    return CallNextHookEx(hKeyboardHook, nCode, wParam, lParam);
}

static LRESULT CALLBACK MouseHookProc(int nCode, WPARAM wParam, LPARAM lParam) {
    if (nCode >= 0) {
        if (panicState == 1 && (wParam == WM_LBUTTONDOWN || wParam == WM_RBUTTONDOWN || wParam == WM_MBUTTONDOWN)) {
            TriggerAlarm();
            return 1; // Block mouse in State 1
        }
        return CallNextHookEx(hMouseHook, nCode, wParam, lParam);
    }
    return CallNextHookEx(hMouseHook, nCode, wParam, lParam);
}

// --- PANIC STATE MACHINE (Exact match with PanicEngine.cpp) ---

void ExecutePanic() {
    DWORD now = GetTickCount();
    if (now - lastPanicTime < 250) {
        return;
    }
    lastPanicTime = now;

    if (panicState == 0) {
        // --- 1st Alt Click: PANIC TRAP MODE (State 1) ---
        SilentZeroVolume();
        SuspendAllBrowsers();

        // Switch to clean Virtual Desktop
        SendVirtualDesktopKey(0x44); // 'D'
        Sleep(600);

        // Spawn VS Code decoy or Notepad
        char localAppData[MAX_PATH];
        char tempDir[MAX_PATH];
        GetEnvironmentVariableA("LOCALAPPDATA", localAppData, MAX_PATH);
        GetTempPathA(MAX_PATH, tempDir);

        std::string vscodePath = std::string(localAppData) + "\\Programs\\Microsoft VS Code\\Code.exe";
        std::string panicDataDir = std::string(tempDir) + "PanicVSCode";

        DWORD dwAttrib = GetFileAttributesA(vscodePath.c_str());
        if (dwAttrib == INVALID_FILE_ATTRIBUTES || (dwAttrib & FILE_ATTRIBUTE_DIRECTORY)) {
            char progFiles[MAX_PATH];
            GetEnvironmentVariableA("ProgramFiles", progFiles, MAX_PATH);
            vscodePath = std::string(progFiles) + "\\Microsoft VS Code\\Code.exe";
            dwAttrib = GetFileAttributesA(vscodePath.c_str());
        }

        if (g_piPanicApp.hProcess) {
            TerminateProcess(g_piPanicApp.hProcess, 0);
            CloseHandle(g_piPanicApp.hProcess);
            CloseHandle(g_piPanicApp.hThread);
            ZeroMemory(&g_piPanicApp, sizeof(g_piPanicApp));
        }

        STARTUPINFOA si = { sizeof(si) };
        si.cb = sizeof(si);
        si.dwFlags = STARTF_USESHOWWINDOW;
        si.wShowWindow = SW_SHOWNORMAL;

        if (dwAttrib != INVALID_FILE_ATTRIBUTES && !(dwAttrib & FILE_ATTRIBUTE_DIRECTORY)) {
            CreateDirectoryA(panicDataDir.c_str(), NULL);
            std::string decoyFile = panicDataDir + "\\PANIC_NOTES.txt";
            FILE* decoy = fopen(decoyFile.c_str(), "w");
            if (decoy) { fprintf(decoy, "// System Operational Analysis\n// Work in progress...\n"); fclose(decoy); }
            std::string cmdLine = "\"" + vscodePath + "\" --user-data-dir \"" + panicDataDir + "\" \"" + decoyFile + "\"";
            std::vector<char> cmdBuf(cmdLine.begin(), cmdLine.end());
            cmdBuf.push_back('\0');
            CreateProcessA(NULL, cmdBuf.data(), NULL, NULL, FALSE, 0, NULL, NULL, &si, &g_piPanicApp);
        } else {
            char npPath[MAX_PATH];
            GetSystemDirectoryA(npPath, MAX_PATH);
            std::string notepadPath = std::string(npPath) + "\\notepad.exe";
            CreateProcessA(notepadPath.c_str(), NULL, NULL, NULL, FALSE, 0, NULL, NULL, &si, &g_piPanicApp);
        }

        panicState = 1;

    } else if (panicState == 1) {
        // --- 2nd Alt Click: SAFE WORKING MODE (State 2) ---
        PlaySoundA(NULL, 0, 0); // Stop alarm
        RestoreVolume();
        panicState = 2;

    } else if (panicState == 2) {
        // --- 3rd Alt Click: RESTORE ORIGINAL DESKTOP (State 0) ---
        if (g_piPanicApp.hProcess) {
            TerminateProcess(g_piPanicApp.hProcess, 0);
            CloseHandle(g_piPanicApp.hProcess);
            CloseHandle(g_piPanicApp.hThread);
            ZeroMemory(&g_piPanicApp, sizeof(g_piPanicApp));
        }
        // Ensure child processes of the decoy editor are closed cleanly
        system("taskkill /F /FI \"WINDOWTITLE eq PANIC_NOTES.txt*\" >nul 2>&1");

        ResumeAllBrowsers();
        SendVirtualDesktopKey(VK_F4); // F4: Close Desktop 2
        RestoreVolume();

        panicState = 0;
    }
}

// --- THREAD FOR HOOK MESSAGE LOOP ---

static DWORD WINAPI HookMessageLoopThread(LPVOID lpParam) {
    CoInitialize(NULL);
    HINSTANCE hInst = GetModuleHandle(NULL);
    hKeyboardHook = SetWindowsHookEx(WH_KEYBOARD_LL, KeyboardHookProc, hInst, 0);
    hMouseHook = SetWindowsHookEx(WH_MOUSE_LL, MouseHookProc, hInst, 0);

    MSG msg;
    while (GetMessage(&msg, NULL, 0, 0)) {
        TranslateMessage(&msg);
        DispatchMessage(&msg);
    }

    if (hKeyboardHook) UnhookWindowsHookEx(hKeyboardHook);
    if (hMouseHook) UnhookWindowsHookEx(hMouseHook);
    CoUninitialize();
    return 0;
}

// --- HOTKEY LISTENER THREAD (Exact match with HotkeyListener.cpp) ---

static DWORD WINAPI HotkeyListenerThread(LPVOID lpParam) {
    while (true) {
        try {
            if ((GetAsyncKeyState(VK_RMENU) & 0x8000) || (GetAsyncKeyState(VK_LMENU) & 0x8000) || (GetAsyncKeyState(VK_MENU) & 0x8000)) {
                bool otherKeyPressed = false;

                // Wait for user to RELEASE physical Alt key so Windows receives pure Win+Ctrl+D
                while ((GetAsyncKeyState(VK_RMENU) & 0x8000) || (GetAsyncKeyState(VK_LMENU) & 0x8000) || (GetAsyncKeyState(VK_MENU) & 0x8000)) {
                    if ((GetAsyncKeyState(VK_TAB) & 0x8000) ||
                        (GetAsyncKeyState(VK_CONTROL) & 0x8000) ||
                        (GetAsyncKeyState(VK_LCONTROL) & 0x8000) ||
                        (GetAsyncKeyState(VK_RCONTROL) & 0x8000) ||
                        (GetAsyncKeyState(VK_ESCAPE) & 0x8000) ||
                        (GetAsyncKeyState(VK_DELETE) & 0x8000) ||
                        (GetAsyncKeyState(VK_F4) & 0x8000) ||
                        (GetAsyncKeyState(VK_LWIN) & 0x8000) ||
                        (GetAsyncKeyState(VK_RWIN) & 0x8000)) {
                        otherKeyPressed = true;
                    }
                    Sleep(15);
                }

                if (!otherKeyPressed) {
                    ExecutePanic();
                }
            }
        } catch (...) {}
        Sleep(30);
    }
    return 0;
}

// --- DLL EXPORTS ---

extern "C" {

__declspec(dllexport) void StartPanicEngine() {
    static bool g_bEngineStarted = false;
    if (g_bEngineStarted) return;
    g_bEngineStarted = true;

    CoInitialize(NULL);

    HMODULE hNtDll = GetModuleHandle("ntdll.dll");
    if (hNtDll) {
        pfnNtSuspendProcess = (NtSuspendProcess)GetProcAddress(hNtDll, "NtSuspendProcess");
        pfnNtResumeProcess = (NtResumeProcess)GetProcAddress(hNtDll, "NtResumeProcess");
    }

    CreateThread(NULL, 0, HookMessageLoopThread, NULL, 0, &g_hookThreadId);
    CreateThread(NULL, 0, HotkeyListenerThread, NULL, 0, NULL);
}

__declspec(dllexport) int TriggerPanicDirect() {
    ExecutePanic();
    return panicState;
}

__declspec(dllexport) int GetPanicState() {
    return panicState;
}

}
