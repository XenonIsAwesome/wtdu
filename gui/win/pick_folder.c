// The Windows folder dialog, Explorer's own (IFileOpenDialog). Other systems get their dialog from
// a program (see platform.blood), so there this only says it cannot.
#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#include <shobjidl.h>

// Shows the dialog, starting in `start` (UTF-8). Writes the folder chosen to `out` as UTF-8 and
// returns its length; 0 when the dialog was cancelled, -1 when it could not be shown.
int32_t wtdu_pick_folder(const uint8_t *start, size_t start_len, uint8_t *out, size_t out_len) {
    HRESULT init = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (FAILED(init)) return -1;
    int32_t result = -1;
    IFileOpenDialog *dialog = NULL;
    if (SUCCEEDED(CoCreateInstance(&CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER,
                                   &IID_IFileOpenDialog, (void **)&dialog))) {
        FILEOPENDIALOGOPTIONS options = 0;
        IFileOpenDialog_GetOptions(dialog, &options);
        IFileOpenDialog_SetOptions(dialog, options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM);

        static wchar_t wide[32768];
        int n = start_len > 0 && start_len < 32767
                    ? MultiByteToWideChar(CP_UTF8, 0, (const char *)start, (int)start_len, wide, 32767)
                    : 0;
        if (n > 0) {
            wide[n] = 0;
            IShellItem *folder = NULL;
            if (SUCCEEDED(SHCreateItemFromParsingName(wide, NULL, &IID_IShellItem, (void **)&folder))) {
                IFileOpenDialog_SetFolder(dialog, folder);
                IShellItem_Release(folder);
            }
        }

        // Owned by our window, which the button was just pressed in, so it opens in front of it.
        HWND owner = GetForegroundWindow();
        DWORD process = 0;
        if (owner) GetWindowThreadProcessId(owner, &process);
        if (process != GetCurrentProcessId()) owner = NULL;

        HRESULT shown = IFileOpenDialog_Show(dialog, owner);
        if (shown == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
            result = 0;
        } else if (SUCCEEDED(shown)) {
            IShellItem *item = NULL;
            if (SUCCEEDED(IFileOpenDialog_GetResult(dialog, &item))) {
                PWSTR path = NULL;
                if (SUCCEEDED(IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &path))) {
                    int length = WideCharToMultiByte(CP_UTF8, 0, path, -1, (char *)out, (int)out_len,
                                                     NULL, NULL);
                    if (length > 1) result = length - 1;
                    CoTaskMemFree(path);
                }
                IShellItem_Release(item);
            }
        }
        IFileOpenDialog_Release(dialog);
    }
    CoUninitialize();
    return result;
}
#else
int32_t wtdu_pick_folder(const uint8_t *start, size_t start_len, uint8_t *out, size_t out_len) {
    (void)start, (void)start_len, (void)out, (void)out_len;
    return -1;
}
#endif
