# 平台档案：每个目标平台的差异点与清单引用的资源。
# 被 new-manifest.ps1 / gui.ps1 使用；make-icons.ps1 生成全部资源的“并集”，
# 这样切换平台时 src\images 永远齐备。

$Platforms = @{
  'win10' = @{
    Label  = 'Windows 10 / 11 / Server 2016+'
    Note   = ''
    Assets = @(
      'Square44x44Logo.png（44x44）',
      'Square150x150Logo.png（150x150）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
  }
  'win81' = @{
    Label  = 'Windows 8.1'
    Note   = '本机（Win10/Server 内核）可注册并激活（实测）'
    Assets = @(
      'Square150x150Logo.png（150x150）',
      'Square30x30Logo.png（30x30）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
  }
  'win8' = @{
    Label  = 'Windows 8'
    Note   = '纯 8.0 清单（6.2.1/6.2.1，无 PRI）：真 8.0 机可装；本机实测也可安装并激活（宿主进入 8.0 兼容模式：UA MSIE 10.0 / Windows NT 6.2 / MSAppHost 1.0）——8.0 最终确认请直接装 dist\for-win80 包'
    Assets = @(
      'Logo.png（150x150）',
      'SmallLogo.png（30x30）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
  }
}
