# Re-export transparent assets from the desktop team's vector master.
# Requires ImageMagick 7 with the RSVG delegate. No tool is needed at app build time.
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$android = Join-Path $root 'android/app/src/main/res/drawable-xxxhdpi'
$ios = Join-Path $root 'ios/Runner/Assets.xcassets/LaunchImage.imageset'
$source = Join-Path $PSScriptRoot 'linyu.svg'

function Export-LinyuMark([string]$Path, [int]$Width, [string]$Canvas) {
    $options = @('-background', 'none', '-density', '288', "RSVG:$source", '-resize', "${Width}x")
    if ($Canvas) {
        $options += @('-gravity', 'center', '-extent', $Canvas)
    }
    magick @options -strip -depth 8 "PNG32:$Path"
    if ($LASTEXITCODE) { throw "Failed to export $Path" }
}

# The launch mark stays 112 logical pixels wide across the native/Flutter handoff.
Export-LinyuMark "$root/assets/paper/linyu-mark.png" (112 * 4)
Export-LinyuMark "$android/launch_mark.png" (112 * 4) '1152x1152'
Export-LinyuMark "$android/launcher_foreground.png" (56 * 4) '432x432'
Export-LinyuMark "$ios/LaunchImage.png" 112 '112x72'
Export-LinyuMark "$ios/LaunchImage@2x.png" 224 '224x144'
Export-LinyuMark "$ios/LaunchImage@3x.png" 336 '336x216'
