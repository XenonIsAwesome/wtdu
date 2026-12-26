// The icon in the window's title bar and on the taskbar. Windows shows a blank one unless the
// program sets it; it is read from wtdu-gui.ico, which is installed beside wtdu-gui.exe.
#include <stdint.h>

#ifdef _WIN32
#include <windows.h>
#include <wchar.h>

struct icons { HICON small_icon; HICON big_icon; int32_t windows; };

static BOOL CALLBACK give_icons(HWND window, LPARAM param) {
    struct icons *icons = (struct icons *)param;
    DWORD process = 0;
    GetWindowThreadProcessId(window, &process);
    if (process == GetCurrentProcessId() && IsWindowVisible(window)) {
        SendMessageW(window, WM_SETICON, ICON_SMALL, (LPARAM)icons->small_icon);
        SendMessageW(window, WM_SETICON, ICON_BIG, (LPARAM)icons->big_icon);
        icons->windows++;
    }
    return TRUE;
}

static HICON load(const wchar_t *path, int width, int height) {
    return (HICON)LoadImageW(NULL, path, IMAGE_ICON, GetSystemMetrics(width),
                             GetSystemMetrics(height), LR_LOADFROMFILE);
}

// Gives this program's windows its icon; returns how many got it.
int32_t wtdu_set_window_icon(void) {
    static wchar_t path[32768];
    DWORD n = GetModuleFileNameW(NULL, path, 32768);
    if (n == 0 || n >= 32768) return 0;
    wchar_t *name = wcsrchr(path, L'\\');
    if (!name || (size_t)(name + 1 - path) + 13 > 32768) return 0;
    wcscpy(name + 1, L"wtdu-gui.ico");
    struct icons icons = { load(path, SM_CXSMICON, SM_CYSMICON), load(path, SM_CXICON, SM_CYICON), 0 };
    if (!icons.small_icon || !icons.big_icon) return 0;
    EnumWindows(give_icons, (LPARAM)&icons);
    return icons.windows;
}
#else
int32_t wtdu_set_window_icon(void) { return 0; }
#endif
