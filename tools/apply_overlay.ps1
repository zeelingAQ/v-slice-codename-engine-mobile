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

# 2) source 整树：CNE 兼容层（funkin/cne）+ CNE 原生类迁移（funkin/game、funkin/backend...）+ shim
#    CNE 的目录（game/backend/editors/menus/options/savedata）与 V-Slice 不重叠，
#    唯一的冲突文件 funkin/import.hx 不在本仓库里（CNE 的全局注入已按目录拆成各自的 import.hx）。
$srcRoot = Join-Path $repo 'source'
if (Test-Path $srcRoot) {
  Get-ChildItem -LiteralPath $srcRoot -Directory | ForEach-Object {
    $dst = Join-Path $Engine ('source\' + $_.Name)
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Copy-Item -Path (Join-Path $_.FullName '*') -Destination $dst -Recurse -Force
  }
  Copy-Item -Path (Join-Path $srcRoot '*.hx') -Destination (Join-Path $Engine 'source') -Force -ErrorAction SilentlyContinue
}
Write-Host "  [layer] source tree (cne overlay + native classes)"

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