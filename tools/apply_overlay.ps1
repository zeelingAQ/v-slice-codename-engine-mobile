# 把本仓库的补丁、CNE 兼容层和转换数据叠到上游 FunkinCrew/Funkin 源码树上。
#
#   ./tools/apply_overlay.ps1 -Engine C:\w\engine
#
param(
  [Parameter(Mandatory = $true)][string]$Engine
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$Engine = (Resolve-Path -LiteralPath $Engine).Path

if (-not (Test-Path -LiteralPath (Join-Path $Engine 'project.hxp'))) {
  throw "找不到 $Engine\project.hxp，请指向上游 Funkin 源码根目录"
}

Write-Host "[overlay] 引擎: $Engine"

# 1) 补丁（4 个，全部对齐上游 source/funkin/... 路径）
Get-ChildItem -LiteralPath (Join-Path $repo 'patches') -Filter *.patch | Sort-Object Name | ForEach-Object {
  & git -C $Engine apply --ignore-whitespace --whitespace=nowarn $_.FullName
  if ($LASTEXITCODE -ne 0) { throw "补丁打不上: $($_.Name)" }
  Write-Host "  [patch] $($_.Name)"
}

# 2) CNE 兼容层
$layerSrc = Join-Path $repo 'source\funkin\cne'
$layerDst = Join-Path $Engine 'source\funkin\cne'
New-Item -ItemType Directory -Force -Path $layerDst | Out-Null
Copy-Item -Path (Join-Path $layerSrc '*') -Destination $layerDst -Recurse -Force
Write-Host "  [layer] source\funkin\cne"

# 3) 数据与资源：preload/data（谱面/舞台/角色）、shared/images、songs
$overlay = Join-Path $repo 'overlay'
foreach ($sub in @('preload', 'shared', 'songs')) {
  $src = Join-Path $overlay $sub
  if (-not (Test-Path -LiteralPath $src)) { continue }
  $dst = Join-Path $Engine "assets\$sub"
  New-Item -ItemType Directory -Force -Path $dst | Out-Null
  Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
  Write-Host "  [assets] assets\$sub"
}

Write-Host '[overlay] 完成'