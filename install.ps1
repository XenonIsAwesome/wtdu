# Installs wtdu from a GitHub release on Windows.
#
#   irm https://raw.githubusercontent.com/XenonIsAwesome/wtdu/main/install.ps1 | iex
#
# Environment:
#   WTDU_VERSION          version to install, e.g. 0.1.0 (default: latest release)
#   WTDU_INSTALL_DIR      where to put wtdu.exe (default: %LOCALAPPDATA%\Programs\wtdu)
#   WTDU_NO_MODIFY_PATH   set to leave the user PATH alone
#   WTDU_BASE_URL         releases URL or local folder, for mirrors and tests
#   WTDU_GUI              1 also installs the graphical app (wtdu-gui), 0 does not; unset: ask
#   WTDU_MODULE_DIR       the PowerShell modules folder for the help topics (default: the user's)
#   WTDU_START_MENU       where the graphical app's shortcut goes (default: the Start menu)

# A script block, so that `iex` leaves no variables behind, and `throw` rather than `exit`,
# which would close the caller's window.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $base = if ($env:WTDU_BASE_URL) { $env:WTDU_BASE_URL } else { 'https://github.com/XenonIsAwesome/wtdu/releases' }
    $from = if ($env:WTDU_VERSION) { "$base/download/v$($env:WTDU_VERSION.TrimStart('v'))" } else { "$base/latest/download" }

    function Get-Release($name, $to) {
        if (Test-Path -LiteralPath "$from/$name") { Copy-Item -LiteralPath "$from/$name" -Destination $to }
        else { Invoke-WebRequest -UseBasicParsing -Uri "$from/$name" -OutFile $to }
    }

    # Not RuntimeInformation.OSArchitecture: it can be null in Windows PowerShell 5.1. A 32-bit
    # shell has the machine's CPU in PROCESSOR_ARCHITEW6432.
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $suffix = switch ($arch) {
        'AMD64' { 'windows-x86_64' }
        'Arm64' { 'windows-aarch64' }
        default { throw "wtdu install: no build for CPU '$arch'" }
    }

    # `Get-Help about_wtdu` finds a topic only inside a module, so this makes one with nothing else
    # in it, for both Windows PowerShell and PowerShell 7. An older release has no topic.
    function Install-HelpTopic($file) {
        if (-not (Test-Path -LiteralPath $file)) { return }
        try {
            $modules = if ($env:WTDU_MODULE_DIR) { @($env:WTDU_MODULE_DIR) } else {
                $documents = [Environment]::GetFolderPath('MyDocuments')
                @((Join-Path $documents 'WindowsPowerShell\Modules'), (Join-Path $documents 'PowerShell\Modules'))
            }
            foreach ($root in $modules) {
                $module = Join-Path $root 'wtdu'
                New-Item -ItemType Directory -Force -Path (Join-Path $module 'en-US') | Out-Null
                Set-Content -LiteralPath (Join-Path $module 'wtdu.psm1') -Value '# Holds the wtdu help topics.'
                Copy-Item -LiteralPath $file -Destination (Join-Path $module 'en-US') -Force
            }
        } catch {
            Write-Host "The help topic was not installed. $_"
        }
    }

    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $sums = Join-Path $tmp 'SHA256SUMS.txt'
        Get-Release 'SHA256SUMS.txt' $sums
        $entries = @{}
        foreach ($line in Get-Content -LiteralPath $sums) {
            $hash, $file = $line -split '\s+', 2
            if ($file) { $entries[$file.TrimStart('*')] = $hash }
        }
        $name = $entries.Keys | Where-Object { $_ -like "wtdu-*-$suffix.zip" } | Select-Object -First 1
        if (-not $name -and $suffix -eq 'windows-aarch64') {
            Write-Host 'No Windows ARM64 build in this release; installing x86-64, which Windows emulates.'
            $name = $entries.Keys | Where-Object { $_ -like 'wtdu-*-windows-x86_64.zip' } | Select-Object -First 1
        }
        if (-not $name) { throw "wtdu install: this release has no archive for $suffix" }

        Write-Host "Downloading $name"
        $zip = Join-Path $tmp $name
        Get-Release $name $zip
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $entries[$name]) {
            throw "wtdu install: checksum mismatch for $name"
        }
        $out = Join-Path $tmp 'out'
        Expand-Archive -LiteralPath $zip -DestinationPath $out

        $dir = if ($env:WTDU_INSTALL_DIR) { $env:WTDU_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'Programs\wtdu' }
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $exe = Join-Path $dir 'wtdu.exe'
        Copy-Item -LiteralPath (Join-Path $out 'wtdu.exe') -Destination $exe -Force
        Write-Host "Installed $(@(& $exe --version)[0]) to $exe"
        Install-HelpTopic (Join-Path $out 'about_wtdu.help.txt')
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            Write-Host 'Note: wtdu needs git, which is not on your PATH.'
        }

        if ($env:WTDU_NO_MODIFY_PATH) {
            Write-Host "Add $dir to your PATH to run wtdu by name."
        } else {
            # Edit the registry value without expanding the %VARIABLES% already in it.
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
            $path = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
            if (($path -split ';') -notcontains $dir) {
                $key.SetValue('Path', (@($path.TrimEnd(';'), $dir) | Where-Object { $_ }) -join ';', 'ExpandString')
                # Setting any variable tells running programs that the environment changed.
                [Environment]::SetEnvironmentVariable('WTDU_PATH_CHANGED', '1', 'User')
                [Environment]::SetEnvironmentVariable('WTDU_PATH_CHANGED', $null, 'User')
                Write-Host "Added $dir to your PATH. Open a new terminal to use it."
            }
            $key.Close()
            if (($env:Path -split ';') -notcontains $dir) { $env:Path = "$env:Path;$dir" }
        }

        # The graphical app: asked about only where there is someone to answer.
        $wanted = $false
        if ($env:WTDU_GUI) {
            $wanted = @('1', 'y', 'yes') -contains $env:WTDU_GUI
        } elseif ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
            $wanted = @('y', 'yes') -contains (Read-Host 'Also install the graphical app (wtdu-gui)? [y/N]')
        }
        if ($wanted) {
            # Whatever goes wrong here, wtdu stays installed.
            try {
                $gui = $entries.Keys | Where-Object { $_ -like "wtdu_gui-*-$suffix.zip" } | Select-Object -First 1
                if (-not $gui -and $suffix -eq 'windows-aarch64') {
                    $gui = $entries.Keys | Where-Object { $_ -like 'wtdu_gui-*-windows-x86_64.zip' } | Select-Object -First 1
                }
                if (-not $gui) {
                    Write-Host "This release has no graphical app for $suffix; only wtdu was installed."
                } else {
                    Write-Host "Downloading $gui"
                    $guiZip = Join-Path $tmp $gui
                    Get-Release $gui $guiZip
                    if ((Get-FileHash -LiteralPath $guiZip -Algorithm SHA256).Hash -ne $entries[$gui]) {
                        throw "checksum mismatch for $gui"
                    }
                    $guiOut = Join-Path $tmp 'gui'
                    Expand-Archive -LiteralPath $guiZip -DestinationPath $guiOut
                    Copy-Item -Path (Join-Path $guiOut '*') -Destination $dir -Force
                    Install-HelpTopic (Join-Path $guiOut 'about_wtdu-gui.help.txt')
                    $menu = if ($env:WTDU_START_MENU) { $env:WTDU_START_MENU } else { [Environment]::GetFolderPath('Programs') }
                    $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $menu 'wtdu.lnk'))
                    $link.TargetPath = Join-Path $dir 'wtdu-gui.exe'
                    $link.IconLocation = Join-Path $dir 'wtdu-gui.ico'
                    $link.WorkingDirectory = $env:USERPROFILE
                    $link.Save()
                    Write-Host "Installed wtdu-gui, with a shortcut in the Start menu."
                }
            } catch {
                Write-Host "The graphical app was not installed; wtdu was. $_"
            }
        }
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
