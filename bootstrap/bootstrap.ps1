function setRegistryValue {
    param([string]$path, [string]$name, $value)

    try {
        $propertyType = if ($value -is [string]) {
            "String"
        } elseif ($value -is [byte[]]) {
            "Binary"
        } elseif ($value -is [string[]]) {
            "MultiString"
        } elseif ($value -is [long] -or $value -is [ulong]) {
            "QWord"
        } elseif ($value -is [byte] -or $value -is [sbyte] -or
            $value -is [short] -or $value -is [ushort] -or
            $value -is [int] -or $value -is [uint] -or $value -is [bool]) {
            "DWord"
        } else {
            throw "Unsupported registry value type '$($value.GetType().FullName)' for $path\$name."
        }

        if (-not (Test-Path -Path $path)) {
            New-Item -Path (Split-Path -Path $path -Parent) `
                -Name (Split-Path -Path $path -Leaf) -ErrorAction Stop | Out-Null
        }

        New-ItemProperty -Force -PropertyType $propertyType `
            -Path $path -Name $name -Value $value -ErrorAction Stop | Out-Null
        Write-Host "$path\$name = $value"
    }
    catch {
        Write-Error $_
    }
}

function setRegistryDword {
    param([string]$path, [string]$name, $value)

    setRegistryValue $path $name $value
}

function createRegKeyInfo {
    param([string]$path, [string]$name, [int]$value)

    return [PSCustomObject]@{
        Path = $path
        Name = $name
        Value = $value
    }
}

$dotPath = "$HOME/.dotfiles"

## Trust the PowerShell Gallery repository
$psGalleryName = "PSGallery"
$psGallery = Get-PSRepository -Name $psGalleryName -ErrorAction SilentlyContinue
if ($null -ne $psGallery -and !$psGallery.Trusted) {
    Set-PSRepository -Name $psGalleryName -InstallationPolicy Trusted
}

## Install PowerShell modules
$psModules = @(
   "posh-git" 
)

Write-Host "Installing PowerShell modules"
if ($IsWindows) {
    $psModulePath = "$env:HOMEDRIVE\PowerShellModules"
    New-Item -ItemType Directory -Path $psModulePath -Force -ErrorAction Stop | Out-Null
}

foreach ($psModuleName in $psModules) {
    $module = if ($IsWindows) {
        $moduleDirectory = Join-Path $psModulePath $psModuleName
        if (Test-Path -Path $moduleDirectory -PathType Container) {
            Get-Module -ListAvailable -Name $moduleDirectory -ErrorAction SilentlyContinue
        }
    } else {
        Get-Module -ListAvailable -Name $psModuleName
    }

    if ($null -eq $module) {
        if ($IsWindows) {
            Save-Module -Name $psModuleName -Path $psModulePath -ErrorAction Stop
        } else {
            Install-Module -Name $psModuleName
        }
    }
}

if ($IsWindows) {
    Write-Host "Installing packages with winget..."
    winget import $dotPath\windows\winget-packages.json --accept-package-agreements


    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") `
        + ";" `
        + [System.Environment]::GetEnvironmentVariable("Path", "User")


    # Set up aliases if we ever need a cmd prompt
    setRegistryValue "HKCU:\Software\Microsoft\Command Processor" `
        AutoRun "$dotPath\windows\win32-rc.cmd"

    # see http://www.experts-exchange.com/OS/Microsoft_Operating_Systems/Windows/A_2155-Keyboard-Remapping-CAPSLOCK-to-Ctrl-and-Beyond.html
    # http://msdn.microsoft.com/en-us/windows/hardware/gg463447.aspx
    $scancodeMapHex = "00,00,00,00,00,00,00,00,02,00,00,00,1d,00,3a,00,00,00,00,00".Split(',') | ForEach-Object { "0x$_" }
    setRegistryValue "HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layout" `
        "Scancode Map" ([byte[]]$scancodeMapHex)

    $explorerRegPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
    $virtualDesktopPinnedAppsRegPath = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops\PinnedApps"
    $themesRegPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"

    # https://learn.microsoft.com/en-us/windows/apps/develop/settings/settings-windows-11
    $regKeys = @(
        # Taskbar alignment
        createRegKeyInfo $explorerRegPath "TaskbarAl" 0

        # Taskbar chat
        createRegKeyInfo $explorerRegPath "TaskbarMn" 0

        createRegKeyInfo $explorerRegPath "ShowCortanaButton" 0
        createRegKeyInfo $explorerRegPath "HideFileExt" 0
        createRegKeyInfo $explorerRegPath "ShowTaskViewButton" 0
        createRegKeyInfo $explorerRegPath "MultiTaskingAltTabFilter" 3
        createRegKeyInfo "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search" "SearchboxTaskbarMode" 0
        createRegKeyInfo "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\PenWorkspace" "PenWorkspaceButtonDesiredVisibility " 0
        createRegKeyInfo "HKCU:\Control Panel\Desktop" "CaretWidth" 2
        createRegKeyInfo $virtualDesktopPinnedAppsRegPath "{6D809377-6AF0-444B-8957-A3773F02200E}\ConEmu\ConEmu64.exe" 0
        createRegKeyInfo $virtualDesktopPinnedAppsRegPath "com.squirrel.Teams.Teams" 0
        createRegKeyInfo $virtualDesktopPinnedAppsRegPath "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App" 0
        createRegKeyInfo $themesRegPath AppsUseLightTheme 0
        createRegKeyInfo $themesRegPath SystemUsesLightTheme 0

        # Disable Windows Narrator shortcut (Win+Enter)
        createRegKeyInfo "HKCU:\Software\Microsoft\Narrator\NoRoam" "WinEnterLaunchEnabled" 0
    )

    foreach ($item in $regKeys) {
        setRegistryDword $item.Path $item.Name $item.Value
    }

    # Set Windows Terminal as the default terminal application
    $consoleStartupPath = "HKCU:\Console\%%Startup"
    setRegistryValue $consoleStartupPath `
        DelegationConsole "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}"
    setRegistryValue $consoleStartupPath `
        DelegationTerminal "{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}"
}

# install VS Code extensions
$vscodeExtensions = @(
    'asvetliakov.vscode-neovim'
    'DavidAnson.vscode-markdownlint'
    'donjayamanne.githistory'
    'James-Yu.latex-workshop'
    'ms-dotnettools.csharp'
    'ms-vscode.powershell'
    'streetsidesoftware.code-spell-checker'
)

if ($null -eq $env:WSL_DISTRO_NAME) {
    # When running under sudo on Linux, run code as the real user
    $runAs = if ($IsLinux -and $env:SUDO_USER) { "sudo -u $env:SUDO_USER" } else { "" }

    $vscodeInstalledExtensions = if ($runAs) {
        & /bin/sh -c "$runAs code --list-extensions"
    } else {
        code --list-extensions
    }

    foreach ($extensionName in $vscodeExtensions) {
        if ($vscodeInstalledExtensions -notcontains $extensionName) {
            if ($runAs) {
                & /bin/sh -c "$runAs code --install-extension $extensionName"
            } else {
                code --install-extension $extensionName
            }
        }
    }
}
