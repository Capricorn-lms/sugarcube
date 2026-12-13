# Legt auf dem Desktop eine Verknuepfung "SugarCube-Steuerung" an.
# Startet die App ohne Konsolenfenster (pythonw).
$dir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$script = Join-Path $dir 'sugarcube_steuerung.pyw'
if (-not (Test-Path $script)) { Write-Host "Nicht gefunden: $script"; exit 1 }

$pyw = $null
foreach ($name in 'pythonw.exe', 'pyw.exe') {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { $pyw = $cmd.Source; break }
}
if (-not $pyw) { Write-Host 'pythonw.exe bzw. pyw.exe nicht gefunden. Ist Python installiert und im PATH?'; exit 1 }

$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'SugarCube-Steuerung.lnk'
$sh  = New-Object -ComObject WScript.Shell
$s   = $sh.CreateShortcut($lnk)
$s.TargetPath       = $pyw
$s.Arguments        = '"' + $script + '"'
$s.WorkingDirectory = $dir
$s.Description      = 'SugarCube-Steuerung'
$s.Save()
Write-Host "Verknuepfung angelegt: $lnk"
Write-Host "Startet: $pyw $script"
