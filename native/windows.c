#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <stdint.h>
#include <wchar.h>

enum { TrayMessage = WM_APP + 1, About = 1, Quit = 2 };
static HWND window, tray;
static NOTIFYICONDATAW icon;
static UINT taskbar_created;
static uint32_t pending;
static ULONGLONG feedback_until;

static void tooltip(const wchar_t *message) {
    lstrcpynW(icon.szTip, message, ARRAYSIZE(icon.szTip));
    if (tray) Shell_NotifyIconW(NIM_MODIFY, &icon);
}

void voice_status_stage(uint32_t stage) {
    static const wchar_t *const labels[] = {
        L"BixBD Voice - Ready", L"BixBD Voice - Listening",
        L"BixBD Voice - Transcribing", L"BixBD Voice - Starting microphone"
    };
    feedback_until = 0;
    tooltip(labels[stage < ARRAYSIZE(labels) ? stage : 0]);
}

void voice_status_feedback(uint32_t code) {
    static const wchar_t *const labels[] = {
        L"BixBD Voice - Copied", L"BixBD Voice - Paste sent",
        L"BixBD Voice - Paste permission required", L"BixBD Voice - Copied. Press Ctrl+V to paste",
        L"BixBD Voice - Copied. Focus changed", L"BixBD Voice - Error. Click for details"
    };
    tooltip(labels[code < ARRAYSIZE(labels) ? code : ARRAYSIZE(labels) - 1]);
    feedback_until = GetTickCount64() + 2000;
}

void voice_status_about(void) {
    MessageBoxW(IsWindowVisible(window) ? window : tray,
                L"BixBD Voice\n\ninfo.bixbd@gmail.com\nhttps://www.bixbd.com/\n"
                L"https://github.com/bixbd/bixbd-voice",
                L"About BixBD Voice", MB_OK | MB_ICONINFORMATION | MB_SETFOREGROUND);
}

static LRESULT CALLBACK tray_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (taskbar_created && msg == taskbar_created) {
        Shell_NotifyIconW(NIM_ADD, &icon);
        return 0;
    }
    if (msg == TrayMessage) {
        if (lp == WM_LBUTTONUP && pending != 3)
            pending = IsWindowVisible(window) && !IsIconic(window) ? 2 : 1;
        if (lp == WM_RBUTTONUP) {
            POINT point;
            HMENU menu = CreatePopupMenu();
            if (!menu) return 0;
            AppendMenuW(menu, MF_STRING, About, L"About BixBD Voice");
            AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
            AppendMenuW(menu, MF_STRING, Quit, L"Quit Voice");
            GetCursorPos(&point);
            SetForegroundWindow(hwnd);
            UINT command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                          point.x, point.y, 0, hwnd, NULL);
            DestroyMenu(menu);
            PostMessageW(hwnd, WM_NULL, 0, 0);
            if (command == About) voice_status_about();
            if (command == Quit) pending = 3;
        }
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static BOOL CALLBACK find_window(HWND candidate, LPARAM unused) {
    (void)unused;
    wchar_t name[64];
    if (GetClassNameW(candidate, name, ARRAYSIZE(name)) &&
        wcscmp(name, L"BloodUiWindowClass") == 0) {
        window = candidate;
        return FALSE;
    }
    return TRUE;
}

static void ensure_config_directory(void) {
    static const wchar_t suffix[] = L"\\.tinyasr-app";
    wchar_t path[32768];
    DWORD capacity = ARRAYSIZE(path) - ARRAYSIZE(suffix);
    DWORD length = GetEnvironmentVariableW(L"USERPROFILE", path, capacity);
    if (length && length < capacity) {
        wcscpy(path + length, suffix);
        CreateDirectoryW(path, NULL);
    }
}

uint32_t voice_status_install(void) {
    ensure_config_directory();
    EnumThreadWindows(GetCurrentThreadId(), find_window, 0);
    if (!window) return 0;
    HINSTANCE instance = GetModuleHandleW(NULL);
    HICON logo = LoadIconW(instance, MAKEINTRESOURCEW(1));
    if (logo) {
        SendMessageW(window, WM_SETICON, ICON_BIG, (LPARAM)logo);
        SendMessageW(window, WM_SETICON, ICON_SMALL, (LPARAM)logo);
    }
    WNDCLASSW cls = {0};
    cls.lpfnWndProc = tray_proc;
    cls.hInstance = instance;
    cls.lpszClassName = L"BixBDVoiceTray";
    if (!RegisterClassW(&cls) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return 0;
    taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
    tray = CreateWindowExW(WS_EX_TOOLWINDOW, cls.lpszClassName, L"BixBD Voice", WS_POPUP,
                           0, 0, 0, 0, NULL, NULL, instance, NULL);
    if (!tray) return 0;
    icon.cbSize = sizeof(icon);
    icon.hWnd = tray;
    icon.uID = 1;
    icon.uFlags = NIF_MESSAGE | NIF_TIP | NIF_ICON;
    icon.uCallbackMessage = TrayMessage;
    icon.hIcon = logo ? logo : LoadIconW(NULL, MAKEINTRESOURCEW(32512));
    lstrcpyW(icon.szTip, L"BixBD Voice - Ready");
    return Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
}

void voice_status_remove(void) {
    if (tray) {
        Shell_NotifyIconW(NIM_DELETE, &icon);
        DestroyWindow(tray);
        tray = NULL;
    }
    UnregisterClassW(L"BixBDVoiceTray", GetModuleHandleW(NULL));
    window = NULL;
    pending = 0;
}

void voice_status_set_access(uint32_t ready) {
    (void)ready;
}

uint32_t voice_status_action(void) {
    if (feedback_until && GetTickCount64() >= feedback_until) voice_status_stage(0);
    uint32_t action = pending;
    pending = 0;
    return action;
}

void voice_status_reveal(void) {
    if (IsIconic(window)) ShowWindow(window, SW_RESTORE);
    SetForegroundWindow(window);
}

void voice_status_yield_focus(void) {
    // ShowWindow(SW_HIDE) in the Blood shell transfers activation.
}

uint32_t voice_status_reduce_motion(void) {
    BOOL enabled = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &enabled, 0);
    return !enabled;
}

uint32_t voice_status_dark(void) {
    DWORD light = 1, size = sizeof(light);
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                 L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &size);
    return !light;
}

static BOOL held(int vk) {
    return (GetAsyncKeyState(vk) & 0x8000) != 0;
}

uint32_t voice_status_key_down(uint32_t right_alt) {
    static BOOL chord;
    if (!right_alt) return held(VK_SPACE);
    if (!held(VK_RMENU)) {
        chord = FALSE;
        return 0;
    }
    // Keep a chord suppressed until Alt is released, including AltGr layouts
    // that generate a simultaneous left Control press.
    for (int vk = VK_BACK; !chord && vk < 255; ++vk)
        if (vk != VK_MENU && vk != VK_RMENU && held(vk)) chord = TRUE;
    return !chord;
}

static HWND target_window, target_control;
static DWORD target_pid;
static uint32_t target_id;

uint32_t voice_paste_access(void) {
    return 1;
}

uint32_t voice_paste_trusted(void) {
    return 1;
}

void voice_paste_open_settings(void) {
}

uint32_t voice_paste_target(void) {
    target_window = GetForegroundWindow();
    target_pid = 0;
    DWORD thread = GetWindowThreadProcessId(target_window, &target_pid);
    GUITHREADINFO gui = {0};
    gui.cbSize = sizeof(gui);
    if (!thread || target_pid == GetCurrentProcessId() || !GetGUIThreadInfo(thread, &gui)) return 0;
    target_control = gui.hwndFocus;
    if (!++target_id) ++target_id;
    return target_id;
}

uint32_t voice_paste_send(uint32_t target) {
    if (!target || target != target_id) return 0;
    DWORD generation = GetClipboardSequenceNumber();
    INPUT keys[4] = {0};
    for (int i = 0; i < 4; ++i) {
        keys[i].type = INPUT_KEYBOARD;
        keys[i].ki.wVk = (i == 0 || i == 3) ? VK_LCONTROL : 'V';
        keys[i].ki.dwFlags = i >= 2 ? KEYEVENTF_KEYUP : 0;
    }
    DWORD pid = 0;
    DWORD thread = GetWindowThreadProcessId(target_window, &pid);
    GUITHREADINFO gui = {0};
    gui.cbSize = sizeof(gui);
    if (!generation || !thread || pid != target_pid || !GetGUIThreadInfo(thread, &gui) ||
        gui.hwndFocus != target_control || GetForegroundWindow() != target_window ||
        held(VK_CONTROL) || held(VK_MENU) || held(VK_SHIFT) ||
        held(VK_LWIN) || held(VK_RWIN) || held('V') ||
        GetClipboardSequenceNumber() != generation) return 0;
    UINT count = SendInput(4, keys, sizeof(INPUT));
    if (count > 0 && count < 4) {
        // Release only keys that this partial sequence left down.
        UINT first = count == 2 ? 2 : 3;
        SendInput(4 - first, keys + first, sizeof(INPUT));
    }
    return count == 4 ? 1 : 3;
}
