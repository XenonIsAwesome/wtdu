// A compiler wrapper for BLOOD_CC, for building wtdu-gui for Windows ARM64. Blood turns GNU inline
// assembly off for fetched packages, and the ARM64 half of intrin.h, which `ui` includes, needs it.
// This runs the real clang with that one flag turned back on. See docs/BLOOD_NOTES.md.
//
// Build it as `clang.exe` (Blood goes by the name to tell that it is Clang), and put the path of the
// real clang in a file named `clang.exe.real` beside it.
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

#define LIMIT 32768 // the longest command line Windows takes

static int fail(const char *what) {
    fprintf(stderr, "windows-arm64-cc: %s (error %lu)\n", what, GetLastError());
    return 1;
}

// The real clang's path, from the file beside this program.
static int real_clang(wchar_t *real, int size) {
    wchar_t self[MAX_PATH + 8];
    DWORD n = GetModuleFileNameW(NULL, self, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    wcscat(self, L".real");
    FILE *f = _wfopen(self, L"r, ccs=UTF-8");
    if (!f) return 0;
    wchar_t *line = fgetws(real, size, f);
    fclose(f);
    if (!line) return 0;
    real[wcscspn(real, L"\r\n")] = 0;
    return real[0] != 0;
}

int main(void) {
    static wchar_t real[LIMIT], command[LIMIT];
    if (!real_clang(real, LIMIT)) return fail("cannot read the .real file");

    // The command line as given, after the program's own name, so that no argument is re-quoted.
    const wchar_t *rest = GetCommandLineW();
    if (*rest == L'"') {
        rest = wcschr(rest + 1, L'"');
        rest = rest ? rest + 1 : L"";
    } else {
        while (*rest && *rest != L' ' && *rest != L'\t') rest++;
    }

    const wchar_t *off = L"-fno-gnu-inline-asm", *on = L"-fgnu-inline-asm";
    int used = swprintf(command, LIMIT, L"\"%ls\"", real);
    if (used < 0) return fail("the command line is too long");
    while (*rest) {
        const wchar_t *found = wcsstr(rest, off);
        size_t before = found ? (size_t)(found - rest) : wcslen(rest);
        size_t added = before + (found ? wcslen(on) : 0);
        if (used + added >= LIMIT) return fail("the command line is too long");
        wmemcpy(command + used, rest, before);
        used += (int)before;
        rest += before;
        if (found) {
            wmemcpy(command + used, on, wcslen(on));
            used += (int)wcslen(on);
            rest += wcslen(off);
        }
    }
    command[used] = 0;

    STARTUPINFOW startup;
    PROCESS_INFORMATION process;
    GetStartupInfoW(&startup);
    if (!CreateProcessW(real, command, NULL, NULL, TRUE, 0, NULL, NULL, &startup, &process))
        return fail("cannot start the real clang");
    WaitForSingleObject(process.hProcess, INFINITE);
    DWORD code = 1;
    if (!GetExitCodeProcess(process.hProcess, &code)) return fail("cannot read clang's exit code");
    return (int)code;
}
