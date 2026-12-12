# 按引擎目录下的 hmm.json 手动安装全部依赖到全局 haxelib 仓库（不建 .haxelib 局部仓库），
# 绕开 hmm/haxelib git 在 Windows 上的 "std@sys_remove_dir" 问题。
# 背景：haxelib 的 git 安装命令在 Windows 上对 hxcpp 会稳定报 "Error: std@sys_remove_dir"
# （它对已存在的库目录做非递归删除），hmm 因此整体失败。这里改成自己 git clone + haxelib dev。
param(
  [string]$Engine = 'C:\w\engine',
  [int]$Retry = 2
)

$ErrorActionPreference = 'Stop'
$repoDir = 'C:\w\libs'
New-Item -ItemType Directory -Force -Path $repoDir | Out-Null

$deps = (Get-Content (Join-Path $Engine 'hmm.json') -Raw | ConvertFrom-Json).dependencies

# 自维护 fork 的依赖重定向（与 Windows 侧 point_libs.py 保持一致）
$overrides = @{
  'flixel' = @{ url = 'https://github.com/zeelingAQ/flixel-unified.git'; ref = '8529c3d44c5017db84a9bc984c2da8156f1b1284' }
  'lime'   = @{ url = 'https://github.com/zeelingAQ/lime-unified.git';   ref = '8a327c058e847fe17e176e11c32934e7bd3c82f1' }
}
Write-Host "依赖总数: $($deps.Count)"
$failed = @()

foreach ($d in $deps) {
  $name = $d.name
  if ($overrides.ContainsKey($name)) {
    $d.type = 'git'
    $d.url  = $overrides[$name].url
    $d.ref  = $overrides[$name].ref
    Write-Host "[override] $name -> $($d.url) @ $($d.ref.Substring(0,7))"
  }
  if ($d.type -eq 'haxelib') {
    $ok = $false
    for ($i = 1; $i -le $Retry; $i++) {
      Write-Host "[haxelib] $name $($d.version)  第 $i 次"
      haxelib --global install $name $($d.version) --quiet
      if ($LASTEXITCODE -eq 0) { $ok = $true; break }
      Start-Sleep -Seconds 3
    }
    if (-not $ok) { $failed += "$name(haxelib)" }
    continue
  }

  $target = Join-Path $repoDir "$name\git"
  if (Test-Path -LiteralPath $target) {
    Remove-Item -Recurse -Force -LiteralPath $target -ErrorAction SilentlyContinue
  }
  New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null

  $ok = $false
  for ($i = 1; $i -le $Retry; $i++) {
    Write-Host "[git] $name $($d.ref)  第 $i 次"
    if (Test-Path -LiteralPath $target) {
      Remove-Item -Recurse -Force -LiteralPath $target -ErrorAction SilentlyContinue
    }
    git clone --filter=blob:none --quiet $d.url $target
    if ($LASTEXITCODE -eq 0) {
      git -C $target checkout --quiet $d.ref
      if ($LASTEXITCODE -eq 0) { $ok = $true; break }
    }
    Start-Sleep -Seconds 3
  }
  if (-not $ok) { $failed += "$name(git)" }
}

# 全部落地后再注册 dev 路径
foreach ($d in ($deps | Where-Object { $_.type -eq 'git' })) {
  $path = Join-Path $repoDir "$($d.name)\git"
  if ($d.dir) { $path = Join-Path $path $d.dir }
  if (-not (Test-Path -LiteralPath $path)) { continue }
  Push-Location $path
  haxelib --global dev $d.name $path --quiet
  if ($LASTEXITCODE -ne 0) { $failed += "$($d.name)(dev)" }
  Pop-Location
}

Write-Host "---- 依赖安装结果 ----"
haxelib --global list
if ($failed.Count -gt 0) {
  throw ("依赖安装失败: " + ($failed -join ', '))
}
Write-Host "全部依赖安装完成"