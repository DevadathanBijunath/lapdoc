# Builds windows\build\LapDoc with the C# compiler that comes with Windows.
# The first time, it downloads Microsoft's WebView2 package (about 10 MB) from nuget.org.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$here = $PSScriptRoot
$out = "$here\build\LapDoc"

# WebView2 shows the page inside the window. The hash makes sure it is the package we tested.
$cache = "$here\build\webview2"
$version = '1.0.4443.33'
$hash = 'A570CB0767DB31C525040C4F889AA32CEDBD71FF92D5FC2E0E98B85F9530D44B'
$package = 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2'
if (-not (Test-Path "$cache\LICENSE.txt")) {
  New-Item -ItemType Directory -Force "$here\build" | Out-Null
  $zip = "$here\build\webview2.zip"
  if (-not (Test-Path $zip)) {
    Invoke-WebRequest -UseBasicParsing "$package/$version/microsoft.web.webview2.$version.nupkg" -OutFile $zip
  }
  if ((Get-FileHash $zip).Hash -ne $hash) {
    throw 'The WebView2 package is not the one expected. Delete build\webview2.zip and try again.'
  }
  Expand-Archive $zip $cache -Force
}

# The app is one folder: LapDoc.exe, the page in app\, and WebView2's three files.
if (Test-Path $out) { Remove-Item $out -Recurse }
New-Item -ItemType Directory -Force "$out\app" | Out-Null
Copy-Item "$here\app\*" "$out\app"
Copy-Item "$here\..\bunny\bunny.js" "$out\app"
Copy-Item "$cache\lib\net462\Microsoft.Web.WebView2.Core.dll" $out
Copy-Item "$cache\lib\net462\Microsoft.Web.WebView2.WinForms.dll" $out
Copy-Item "$cache\runtimes\win-x64\native\WebView2Loader.dll" $out
Copy-Item "$here\..\LICENSE" "$out\LICENSE.txt"
Copy-Item "$cache\LICENSE.txt" "$out\WebView2 license.txt"

$compiler = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $compiler /nologo /target:winexe /platform:x64 /optimize+ "/out:$out\LapDoc.exe" `
  "/win32manifest:$here\src\app.manifest" "/win32icon:$here\src\LapDoc.ico" `
  "/r:$out\Microsoft.Web.WebView2.Core.dll" "/r:$out\Microsoft.Web.WebView2.WinForms.dll" `
  /r:System.Web.Extensions.dll "$here\src\*.cs"
if ($LASTEXITCODE -ne 0) { throw 'The build failed.' }
"Built $out"
