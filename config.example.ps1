# From the unpacked Windows directory. Use your computer's private IP to enable LAN.
$env:JZY_BIND = '127.0.0.1'
$env:JZY_DATA = Join-Path $env:LOCALAPPDATA 'Jiezheyong\data'
$env:JZY_EXPORT = Join-Path $env:USERPROFILE 'Pictures\Jiezheyong'
$env:JZY_DEMO = '0'
.\jiezheyong.exe
