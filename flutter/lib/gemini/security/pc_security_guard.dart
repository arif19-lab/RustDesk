import 'dart:convert';
import 'dart:io';

/// Risk classification tiers for PC automation tools.
enum ToolRiskTier {
  /// Pure read-only / observation tools (inspection, searching, read_file, system_stats).
  low,

  /// Routine UI pointer and keyboard interactions responding to user intent.
  medium,

  /// State-changing, mutating, or potentially disruptive operations (file overwriting,
  /// process termination, mutating PowerShell scripts, system sleep).
  high,
}

/// Central Security and Risk-Based Execution Guardrail for Kyura AI.
/// Enforces SSRF prevention, sensitive path protection, and Human-in-the-Loop (HITL)
/// confirmation gates while honoring absolute user sovereign authority when permission is granted.
abstract class PcSecurityGuard {
  /// Evaluates whether an action targets a local, loopback, or private network address (SSRF).
  static bool isPrivateIpOrHost(String host) {
    final h = host.toLowerCase().trim();
    if (h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '0.0.0.0') {
      return true;
    }
    if (h.startsWith('127.') ||
        h.startsWith('10.') ||
        h.startsWith('192.168.') ||
        h.startsWith('169.254.')) {
      return true;
    }
    final ip = InternetAddress.tryParse(h);
    if (ip != null) {
      if (ip.isLoopback || ip.isLinkLocal) return true;
      if (ip.type == InternetAddressType.IPv4) {
        final raw = ip.rawAddress;
        if (raw[0] == 10) return true;
        if (raw[0] == 172 && raw[1] >= 16 && raw[1] <= 31) return true;
        if (raw[0] == 192 && raw[1] == 168) return true;
        if (raw[0] == 169 && raw[1] == 254) return true;
      }
    }
    return false;
  }

  /// Blocks access to Windows core security databases (SAM, SYSTEM, NTDS.dit) and private SSH keys.
  static bool isRestrictedSystemPath(String path) {
    final norm = path.toLowerCase().replaceAll('/', '\\');
    if (norm.contains(r'\windows\system32\config\sam') ||
        norm.contains(r'\windows\system32\config\security') ||
        norm.contains(r'\windows\system32\config\system') ||
        norm.contains(r'\windows\system32\config\software') ||
        norm.contains(r'\windows\system32\config\default') ||
        norm.contains(r'\windows\ntds\ntds.dit')) {
      return true;
    }
    if (norm.contains(r'\.ssh\id_rsa') ||
        norm.contains(r'\.ssh\id_ed25519') ||
        norm.contains(r'\.ssh\id_ecdsa') ||
        norm.endsWith(r'\id_rsa') ||
        norm.endsWith(r'\id_ed25519')) {
      return true;
    }
    return false;
  }

  /// Categorizes whether a PowerShell command performs destructive, file-writing,
  /// process-killing, or system-modifying operations that warrant confirmation.
  /// Harmless inspection and window-management commands (e.g. Get-*, ShowWindow, MinimizeAll)
  /// execute immediately without friction.
  static bool isMutatingShellCommand(String cmd) {
    final lower = cmd.toLowerCase().trim();
    final mutatingPatterns = [
      RegExp(r'\b(remove-item|del|erase|rm|rmdir|rd)\b'),
      RegExp(r'\b(set-content|add-content|clear-content|out-file|new-item|move-item|rename-item|copy-item)\b'),
      RegExp(r'\b(stop-process|taskkill|kill|stop-service|restart-service|disable-)\b'),
      RegExp(r'\b(reg|set-itemproperty|new-itemproperty|remove-itemproperty|set-executionpolicy)\b'),
      RegExp(r'\b(netsh|schtasks|icacls|takeown|shutdown|restart-computer|stop-computer)\b'),
      RegExp(r'(^|\s)(>|>>)\s*\S'),
    ];
    return mutatingPatterns.any((re) => re.hasMatch(lower));
  }

  /// Detects catastrophic physical disk/hardware bricking operations.
  static String? checkCatastrophicCommand(String command) {
    final cleanCmd = command.replaceAll('`', '');
    final lower = cleanCmd.toLowerCase().trim();

    // Block base64 encoded execution bypasses:
    final encodedRegex =
        RegExp(r'-(?:e|ec|enc|encodedcommand)\b', caseSensitive: false);
    if (encodedRegex.hasMatch(lower)) {
      return 'Execution blocked by security guardrail: Encoded or obfuscated command execution is prohibited.';
    }

    final catastrophicOps = [
      'format-volume',
      'format-partition',
      'clear-disk',
      'initialize-disk',
      'diskpart',
      'bcdedit',
      'remove-item -recurse -force c:\\',
      'del /s /q c:\\',
      'rmdir /s /q c:\\',
      'rm -rf /',
      'downloadstring',
      'invoke-expression',
      'iex ',
      'invoke-item',
      'stop-computer',
      'restart-computer',
    ];
    for (final op in catastrophicOps) {
      if (lower.contains(op)) {
        return 'Execution blocked by security guardrail: Potentially destructive disk/system operation detected ("$op").';
      }
    }
    return null;
  }

  /// Human-in-the-Loop (HITL) Permission Gate.
  /// If an action is high-risk and the user has NOT yet confirmed, returns a suspension payload
  /// instructing the model to ask the user.
  /// If the user confirmed (confirmed == true), returns null, granting full sovereign execution authority!
  static String? checkConfirmationRequired({
    required String toolName,
    required Map<String, dynamic> args,
  }) {
    // When the user has granted explicit permission, sovereign authority permits execution:
    if (args['confirmed'] == true) {
      return null;
    }

    if (toolName == 'kill_app') {
      final target = args['name'] ?? args['pid'] ?? 'process';
      return jsonEncode({
        'status': 'CONFIRMATION_REQUIRED',
        'risk': 'HIGH',
        'action': 'Force terminate process/application "$target"',
        'instruction':
            'Do not execute yet. Explicitly ask the user in voice for confirmation before closing the application. When the user confirms verbally, re-call kill_app with confirmed: true.',
      });
    }

    if (toolName == 'run_shell_command') {
      final cmd = args['command']?.toString() ?? '';
      if (isMutatingShellCommand(cmd)) {
        return jsonEncode({
          'status': 'CONFIRMATION_REQUIRED',
          'risk': 'HIGH',
          'action': 'Execute system command: "$cmd"',
          'instruction':
              'Do not execute yet. Briefly ask the user in voice for confirmation: state the command purpose and ask if they approve. When confirmed, re-call run_shell_command with confirmed: true.',
        });
      }
    }

    if (toolName == 'write_file') {
      final path = args['path']?.toString() ?? '';
      return jsonEncode({
        'status': 'CONFIRMATION_REQUIRED',
        'risk': 'HIGH',
        'action':
            '${args['append'] == true ? 'Append to' : 'Create or overwrite'} file at "$path"',
        'instruction':
            'Do not execute yet. Briefly ask the user in voice for confirmation before writing to this file. When confirmed, re-call write_file with confirmed: true.',
      });
    }

    if (toolName == 'sleep_pc') {
      return jsonEncode({
        'status': 'CONFIRMATION_REQUIRED',
        'risk': 'HIGH',
        'action':
            'Put PC to sleep (this will suspend the workstation and disconnect the live voice session)',
        'instruction':
            'Do not execute yet. Verbally warn the user that putting the PC to sleep will suspend the system and disconnect this voice session, and ask if they want to proceed. When confirmed, re-call sleep_pc with confirmed: true.',
      });
    }

    return null;
  }
}
