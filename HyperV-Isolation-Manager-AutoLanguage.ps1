#requires -Version 5.1
#requires -RunAsAdministrator
<#
.SYNOPSIS
  Hyper-V Isolation Manager / Hyper-V 隔离管理器

.DESCRIPTION
  Deploy, reinstall, and manage an existing Windows 11 Enterprise LTSC VM.
  Choose the interface language once at startup. Use [D] to manage the
  current Windows account's VMConnect Enhanced Session display settings.

  部署、重装并管理 Windows 11 企业版 LTSC 虚拟机。启动时确认一次界面语言。
  主菜单 [D] 管理当前 Windows 账户下的 VMConnect 增强会话显示设置。

.NOTES
  Use elevated Windows PowerShell 5.1 or PowerShell 7 on a Hyper-V host.
  Uses the same App-Isolation.config.json as earlier versions.
  请在 Hyper-V 宿主机通过管理员 PowerShell 运行。沿用现有配置文件。
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Initialize-UiLanguage {
    $default = if ((Get-UICulture).TwoLetterISOLanguageName -eq 'zh') { '1' } else { '2' }
    $choice = ([string](Read-Host "显示语言 / Display language [1] 简体中文 [2] English (Enter=$default)")).Trim()
    if ($choice -notin '1','2') { $choice = $default }
    $script:UseChinese = $choice -eq '1'
}

function Get-UiText {
    param([string]$English, [string]$Chinese)
    if ($script:UseChinese) { $Chinese } else { $English }
}

Initialize-UiLanguage

# ------------------------------ UI helpers ------------------------------

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch {
    Write-Warning $(Get-UiText 'Windows Forms dialogs unavailable. You can still type paths manually.' "无法打开 Windows 文件对话框，可手动输入路径。")
}

function Get-UiDisplayValue {
    param($Value)

    if (-not $script:UseChinese) { return $Value }
    switch -Exact ([string]$Value) {
        'True' { '是' }
        'False' { '否' }
        'On' { '开启' }
        'Off' { '关闭' }
        'Running' { '运行中' }
        'Saved' { '已保存' }
        'Paused' { '已暂停' }
        'Starting' { '正在启动' }
        'Stopping' { '正在关闭' }
        'Up' { '已连接' }
        'Down' { '未连接' }
        'OK' { '正常' }
        'Disabled' { '已禁用' }
        'PASS' { '通过' }
        'WARN' { '警告' }
        'FAIL' { '失败' }
        'InternetOnlyNAT' { '仅互联网 NAT' }
        'RestrictedNAT' { '受限 NAT' }
        'NAT' { '普通 NAT' }
        'Internal' { '内部' }
        'External' { '外部' }
        'Private' { '专用' }
        'Disconnected' { '已断开' }
        'Inbound' { '入站' }
        'Outbound' { '出站' }
        'Both' { '双向' }
        'Allow' { '允许' }
        'Deny' { '拒绝' }
        'Block' { '阻止' }
        'Meter' { '计量' }
        'Any' { '任意' }
        'Production' { '生产' }
        'Standard' { '标准' }
        default { $Value }
    }
}

function Get-UiDisplayField {
    param([string[]]$Names)

    $labels = @{
        Status = '状态'; Check = '检查项'; Details = '详情'; Name = '名称'; State = '状态'
        Generation = '代数'; CPUUsage = 'CPU 使用率'; MemoryAssigned = '已分配内存（字节）'; Uptime = '运行时长'
        DynamicMemoryEnabled = '动态内存'; Startup = '启动内存（字节）'; Minimum = '最小内存（字节）'
        Maximum = '最大值'; Buffer = '缓冲区（%）'; Count = $(Get-UiText 'vCPU count' '虚拟 CPU 数量'); Reserve = 'CPU 保留（%）'; RelativeWeight = 'CPU 相对权重'
        SwitchName = '交换机'; SwitchType = '交换机类型'; MacAddress = 'MAC 地址'
        DisplayName = '显示名称'; Enabled = '已启用'; Direction = '方向'; Action = '动作'; Profile = '防火墙配置文件'
        RemoteAddress = '远程地址'; RemoteAddressType = '远程地址类型'; LocalAddress = '本地地址'
        LocalAddressType = '本地地址类型'; MeteredMegabytes = '计量流量（MB）'
        SecureBoot = '安全启动'; SecureBootTemplateId = '安全启动模板 ID'; TpmEnabled = '虚拟 TPM'; Shielded = '受屏蔽'
        ControllerType = '控制器类型'; ControllerNumber = '控制器编号'; ControllerLocation = '槽位'; Path = '路径'
        Source = '映像来源'; ImageIndex = '映像索引'; ImageName = '映像名称'; ImageDescription = '映像说明'
        ComputerName = '计算机名'; AdapterCount = '网卡数量'; Adapters = '网卡'; Adapter = '网卡'
        IPv4 = 'IPv4 地址'; Gateway = '网关'; DNS = 'DNS 服务器'; BlockedIPv4Ranges = '拦截的 IPv4 范围数'
        BlockedIPv6Ranges = '拦截的 IPv6 范围数'; SnapshotType = '检查点类型'; CreationTime = '创建时间'
    }
    $translatedValues = 'Status', 'State', 'SwitchType', 'Enabled', 'Direction', 'Action', 'Profile',
        'SecureBoot', 'TpmEnabled', 'Shielded', 'DynamicMemoryEnabled', 'SnapshotType'

    foreach ($name in $Names) {
        if (-not $labels.ContainsKey($name)) {
            throw (Get-UiText "Unknown display field: $name" "未知的显示字段：$name")
        }
        $label = if ($script:UseChinese) { $labels[$name] } else { $name }
        $property = '$_.{0}' -f $name
        $expression = if ($name -in $translatedValues) { "Get-UiDisplayValue $property" } else { $property }
        @{ Label = $label; Expression = [scriptblock]::Create($expression) }
    }
}

function Show-OpenFileDialog {
    param(
        [string]$Title = $(Get-UiText 'Select a file' '选择文件'),
        [string]$Filter = $(Get-UiText 'All files (*.*)|*.*' '所有文件 (*.*)|*.*'),
        [string]$InitialDirectory = ''
    )
    try {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = $Title
        $dlg.Filter = $Filter
        $dlg.Multiselect = $false
        if ($InitialDirectory -and (Test-Path $InitialDirectory)) {
            $dlg.InitialDirectory = $InitialDirectory
        }
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dlg.FileName
        }
    } catch {
        Write-Warning $(if ($script:UseChinese) { "文件选择窗口出错：$($_.Exception.Message)" } else { "File picker failed: $($_.Exception.Message)" })
    }
    return $null
}

function Show-FolderDialog {
    param(
        [string]$Description = $(Get-UiText 'Select a folder' '选择文件夹'),
        [string]$SelectedPath = ''
    )
    try {
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = $Description
        $dlg.ShowNewFolderButton = $true
        if ($SelectedPath -and (Test-Path $SelectedPath)) {
            $dlg.SelectedPath = $SelectedPath
        }
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dlg.SelectedPath
        }
    } catch {
        Write-Warning $(if ($script:UseChinese) { "文件夹选择窗口出错：$($_.Exception.Message)" } else { "Folder picker failed: $($_.Exception.Message)" })
    }
    return $null
}

function Read-Text {
    param([string]$Prompt, [string]$Default = '')
    $v = Read-Host "$Prompt [$Default]"
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default }
    return $v.Trim()
}

function Read-Int {
    param(
        [string]$Prompt,
        [int]$Default,
        [int]$Min = 1,
        [int]$Max = 65535
    )
    while ($true) {
        $raw = Read-Host "$Prompt [$Default]"
        if ([string]::IsNullOrWhiteSpace($raw)) { return $Default }
        $n = 0
        if ([int]::TryParse($raw, [ref]$n) -and $n -ge $Min -and $n -le $Max) {
            return $n
        }
        Write-Warning $(if ($script:UseChinese) { "请输入 $Min 到 $Max 之间的整数。" } else { "Enter an integer between $Min and $Max." })
    }
}

function Read-YesNo {
    param([string]$Prompt, [bool]$Default = $false)
    $suffix = if ($Default) { Get-UiText 'Y/n' '是/否，回车默认是' }
        else { Get-UiText 'y/N' '是/否，回车默认否' }
    $v = Read-Host "$Prompt [$suffix]"
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default }
    return ($v.Trim().ToLowerInvariant() -in @('y','yes','是'))
}

function Pause-Menu {
    [void](Read-Host $(Get-UiText 'Press Enter to continue' '按 Enter 继续'))
}

function Write-Header {
    param([string]$Title)
    Clear-Host
    Write-Host ''
    Write-Host ('=' * 72) -ForegroundColor DarkCyan
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host ('=' * 72) -ForegroundColor DarkCyan
    Write-Host ''
}

function Require-HyperV {
    Import-Module Hyper-V -ErrorAction Stop
    foreach ($cmd in @('Get-VM','New-VM','New-VMSwitch','Set-VMMemory','Set-VMProcessor')) {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
            throw $(if ($script:UseChinese) { "找不到 Hyper-V 命令 $cmd。请启用 Hyper-V 后重新启动电脑。" } else { "Hyper-V command '$cmd' is unavailable. Enable Hyper-V and reboot." })
        }
    }
}

# ------------------------------ Configuration ------------------------------

$script:Config = $null
$script:ConfigPath = Join-Path $PSScriptRoot 'App-Isolation.config.json'

function Save-Config {
    if ($null -eq $script:Config) { return }
    $script:Config | ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $script:ConfigPath -Encoding UTF8
}

function Load-Config {
    if (Test-Path -LiteralPath $script:ConfigPath) {
        try {
            $script:Config = Get-Content -LiteralPath $script:ConfigPath -Raw |
                ConvertFrom-Json
            # Migrate configuration files created by earlier manager versions.
            if ($null -eq $script:Config.PSObject.Properties['ManagedAclRules']) {
                $script:Config | Add-Member -NotePropertyName ManagedAclRules -NotePropertyValue @()
            }
            if ($null -eq $script:Config.PSObject.Properties['ExtraBlockedCidrs']) {
                $script:Config | Add-Member -NotePropertyName ExtraBlockedCidrs -NotePropertyValue @()
            }
            if ($null -eq $script:Config.PSObject.Properties['GuestLanBlock']) {
                $script:Config | Add-Member -NotePropertyName GuestLanBlock -NotePropertyValue $false
            }
            return
        } catch {
            Write-Warning $(if ($script:UseChinese) { "无法读取配置文件：$($_.Exception.Message)" } else { "Config file could not be read: $($_.Exception.Message)" })
        }
    }
    $script:Config = $null
}

function New-DefaultConfig {
    return [pscustomobject]@{
        VMName = 'App-Isolation'
        Root = Join-Path $env:SystemDrive 'HyperV-Isolation'
        IsoPath = ''
        VMSwitchName = 'App-Isolation-Internal'
        NatName = 'App-Isolation-NAT'
        Subnet = '192.168.250.0/24'
        Gateway = '192.168.250.1'
        GuestIP = '192.168.250.10'
        PrefixLength = 24
        DnsServers = @('1.1.1.1','9.9.9.9')
        VCPU = 4
        StartupGB = 4
        MinimumGB = 4
        MaximumGB = 10
        DiskGB = 100
        NetworkMode = 'InternetOnlyNAT'
        HostInboundBlock = $true
        GuestLanBlock = $false
        ManagedAclRules = @()
        ExtraBlockedCidrs = @()
    }
}

function Get-VMConfig {
    if ($null -eq $script:Config) { throw $(Get-UiText 'No manager configuration loaded.' '管理器尚未加载配置。') }
    return $script:Config
}

function Set-ManagerConfigProperty {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [AllowNull()][object]$Value
    )

    $cfg = Get-VMConfig

    # Add-Member -Force replaces an existing member instead of invoking its
    # potentially constrained setter. Keep the value JSON-serializable.
    Add-Member -InputObject $cfg `
        -MemberType NoteProperty `
        -Name $Name `
        -Value $Value `
        -Force `
        -ErrorAction Stop
}

function Select-RootFolder {
    param([switch]$DeferSave)
    $cfg = Get-VMConfig
    $selected = Show-FolderDialog -Description $(Get-UiText 'Choose the Hyper-V isolation workspace folder' '选择 Hyper-V 隔离工作区文件夹') -SelectedPath $cfg.Root
    if (-not $selected) {
        $selected = Read-Text $(Get-UiText 'Workspace folder path' '工作区文件夹路径') $cfg.Root
    }
    if ([string]::IsNullOrWhiteSpace($selected)) { throw $(Get-UiText 'Workspace folder is required.' '必须指定工作区文件夹。') }
    $cfg.Root = [IO.Path]::GetFullPath($selected)
    if (-not $DeferSave) { Save-Config }
}

function Select-IsoFile {
    param([switch]$DeferSave)
    $cfg = Get-VMConfig
    $selected = Show-OpenFileDialog -Title $(Get-UiText 'Select Windows 11 Enterprise LTSC ISO' '选择 Windows 11 企业版 LTSC 安装 ISO') `
        -Filter $(Get-UiText 'ISO image (*.iso)|*.iso|All files (*.*)|*.*' 'ISO 映像 (*.iso)|*.iso|所有文件 (*.*)|*.*')
    if (-not $selected) {
        $selected = Read-Text $(Get-UiText 'ISO file path' 'ISO 文件路径') $cfg.IsoPath
    }
    if (-not $selected -or [IO.Path]::GetExtension($selected) -ne '.iso' -or
        -not (Test-Path -LiteralPath $selected -PathType Leaf)) {
        throw $(if ($script:UseChinese) { "请选择一个现有的 ISO 文件：$selected" } else { "Select an existing .iso file: $selected" })
    }
    $cfg.IsoPath = [IO.Path]::GetFullPath($selected)
    if (-not $DeferSave) { Save-Config }
}

# ------------------------------ IP/network helpers ------------------------------

function Convert-IPv4ToUInt32 {
    param([Parameter(Mandatory=$true)][string]$Address)

    $ip = [Net.IPAddress]::Parse($Address)
    if ($ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) {
        throw $(if ($script:UseChinese) { "无效的 IPv4 地址：$Address" } else { "Not an IPv4 address: $Address" })
    }

    $b = $ip.GetAddressBytes()
    $value = ([uint64]$b[0] * [uint64]16777216) +
             ([uint64]$b[1] * [uint64]65536) +
             ([uint64]$b[2] * [uint64]256) +
             [uint64]$b[3]

    return [uint64]$value
}

function Convert-UInt32ToIPv4 {
    param([Parameter(Mandatory=$true)][object]$Value)

    # PowerShell may unwrap or wrap pipeline values depending on call context.
    # Accept a single-element array, but fail clearly on unexpected multi-value input.
    if ($Value -is [System.Array]) {
        if ($Value.Count -ne 1) {
            throw $(if ($script:UseChinese) { "Convert-UInt32ToIPv4 需要一个数值，实际收到含 $($Value.Count) 项的数组。" } else { "Convert-UInt32ToIPv4 expected one numeric value, received an array with $($Value.Count) elements." })
        }
        $Value = $Value[0]
    }

    $number = [uint64]$Value
    if ($number -gt [uint64]4294967295) {
        throw $(if ($script:UseChinese) { "IPv4 整数超出范围：$number" } else { "IPv4 integer is out of range: $number" })
    }

    # BitConverter returns little-endian bytes on Windows; reverse to network order.
    $bytes = [BitConverter]::GetBytes([uint32]$number)
    [Array]::Reverse($bytes)
    return ([Net.IPAddress]::new([byte[]]$bytes)).ToString()
}

function Get-CidrRange {
    param([Parameter(Mandatory=$true)][string]$Cidr)

    $parts = $Cidr.Split('/')
    if ($parts.Count -ne 2) { throw $(if ($script:UseChinese) { "无效的 CIDR：$Cidr" } else { "Invalid CIDR: $Cidr" }) }

    $ip = [uint64](Convert-IPv4ToUInt32 -Address $parts[0])
    $prefix = 0
    if (-not [int]::TryParse($parts[1], [ref]$prefix) -or $prefix -lt 0 -or $prefix -gt 32) {
        throw $(if ($script:UseChinese) { "无效的前缀：$Cidr" } else { "Invalid prefix: $Cidr" })
    }

    # All IPv4 integer values are exactly representable as Double.
    $size = [uint64][math]::Pow(2.0, 32 - $prefix)
    $start = [uint64]([math]::Floor(([double]$ip) / ([double]$size)) * ([double]$size))
    $end = [uint64]($start + $size - [uint64]1)

    return [pscustomobject]@{
        Start  = [uint64]$start
        End    = [uint64]$end
        Prefix = [int]$prefix
    }
}

function Get-PrivateRangesExceptSubnet {
    param([string]$ExcludeCidr)
    $excluded = Get-CidrRange $ExcludeCidr
    $blocks = @('10.0.0.0/8','172.16.0.0/12','192.168.0.0/16')
    $result = New-Object System.Collections.Generic.List[string]

    foreach ($block in $blocks) {
        $r = Get-CidrRange $block
        if ($excluded.End -lt $r.Start -or $excluded.Start -gt $r.End) {
            $result.Add("$(Convert-UInt32ToIPv4 $r.Start)-$(Convert-UInt32ToIPv4 $r.End)")
            continue
        }
        if ($excluded.Start -gt $r.Start) {
            $result.Add("$(Convert-UInt32ToIPv4 $r.Start)-$(Convert-UInt32ToIPv4 ($excluded.Start - 1))")
        }
        if ($excluded.End -lt $r.End) {
            $result.Add("$(Convert-UInt32ToIPv4 ($excluded.End + 1))-$(Convert-UInt32ToIPv4 $r.End)")
        }
    }
    return @($result)
}

function Test-SubnetOverlapWithHost {
    param([string]$Cidr)
    $candidate = Get-CidrRange $Cidr
    $addresses = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notlike '127.*' -and
            $_.IPAddress -notlike '169.254.*' -and
            $_.InterfaceAlias -ne "vEthernet ($($script:Config.VMSwitchName))"
        }
    foreach ($a in $addresses) {
        try {
            $prefix = [int]$a.PrefixLength
            $hostIp = Convert-IPv4ToUInt32 $a.IPAddress
            $size = [uint64][math]::Pow(2,32-$prefix)
            $start = [uint64]([math]::Floor($hostIp/$size)*$size)
            $end = $start + $size - 1
            if (-not ($candidate.End -lt $start -or $candidate.Start -gt $end)) {
                return $true
            }
        } catch {}
    }
    return $false
}

function Test-PrivateCidr {
    param([string]$Cidr)
    $r = Get-CidrRange $Cidr
    foreach ($block in @('10.0.0.0/8','172.16.0.0/12','192.168.0.0/16')) {
        $b = Get-CidrRange $block
        if ($r.Start -ge $b.Start -and $r.End -le $b.End) { return $true }
    }
    return $false
}

# ------------------------------ Firewall helpers ------------------------------

$script:HostRuleGroup = 'App-Isolation-Manager'
$script:HostRuleName = 'App-Isolation-Block-VM-To-Host'

function Get-HostLocalAddresses {
    $items = Get-NetIPAddress -ErrorAction SilentlyContinue |
        Where-Object {
            $_.AddressState -eq 'Preferred' -and
            $_.IPAddress -notin @('127.0.0.1','::1','0.0.0.0','::') -and
            $_.IPAddress -notmatch '^127\.' -and
            $_.IPAddress -notmatch '^169\.254\.' -and
            $_.IPAddress -notmatch '^fe80:'
        }
    return @($items | ForEach-Object { $_.IPAddress } | Where-Object { $_ } | Select-Object -Unique)
}

function Set-HostInboundBlock {
    param([bool]$Enable)
    $cfg = Get-VMConfig
    $existing = Get-NetFirewallRule -Group $script:HostRuleGroup -ErrorAction SilentlyContinue
    if ($existing) {
        $existing | Remove-NetFirewallRule
    }

    if ($Enable) {
        $localAddresses = @(Get-HostLocalAddresses)
        if ($localAddresses.Count -eq 0) {
            throw $(Get-UiText 'No usable host IP addresses were detected. Host inbound firewall rule was not created.' '未检测到可用的宿主 IP 地址，未创建宿主入站防火墙规则。')
        }

        New-NetFirewallRule `
            -Name $script:HostRuleName `
            -DisplayName $(Get-UiText 'App Isolation - Block VM subnet to host addresses' '应用隔离：阻止虚拟机子网访问宿主地址') `
            -Group $script:HostRuleGroup `
            -Direction Inbound `
            -Action Block `
            -RemoteAddress $cfg.Subnet `
            -LocalAddress $localAddresses `
            -Profile Any `
            -Enabled True | Out-Null
        $cfg.HostInboundBlock = $true
    } else {
        $cfg.HostInboundBlock = $false
    }
    Save-Config
}

function ConvertTo-NetworkCidr {
    param(
        [string]$IPAddress,
        [int]$PrefixLength
    )
    $ip = [System.Net.IPAddress]::Parse($IPAddress)
    $bytes = $ip.GetAddressBytes()
    $maxBits = $bytes.Length * 8
    if ($PrefixLength -lt 0 -or $PrefixLength -gt $maxBits) {
        throw $(if ($script:UseChinese) { "地址 $IPAddress/$PrefixLength 的前缀长度无效。" } else { "Invalid prefix length for $IPAddress/$PrefixLength" })
    }

    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bitsLeft = $PrefixLength - ($i * 8)
        if ($bitsLeft -ge 8) {
            continue
        } elseif ($bitsLeft -le 0) {
            $bytes[$i] = 0
        } else {
            $mask = (0xFF -shl (8 - $bitsLeft)) -band 0xFF
            $bytes[$i] = [byte]($bytes[$i] -band $mask)
        }
    }
    $network = ([System.Net.IPAddress]::new([byte[]]$bytes)).ToString()
    return "$network/$PrefixLength"
}

function Get-DetectedHostLanCidrs {
    # RFC1918 is always blocked separately. This detects physical-interface
    # on-link IPv6 prefixes, including ULA/global LAN prefixes not in RFC1918.
    $result = New-Object System.Collections.Generic.List[string]
    $physical = Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'Up' }

    foreach ($adapter in $physical) {
        $addresses = Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -ErrorAction SilentlyContinue |
            Where-Object {
                $_.AddressState -eq 'Preferred' -and
                $_.PrefixLength -gt 0 -and
                $_.IPAddress -notmatch '^127\.' -and
                $_.IPAddress -notmatch '^169\.254\.' -and
                $_.IPAddress -notmatch '^fe80:'
            }

        foreach ($address in $addresses) {
            try {
                if ($address.IPAddress.Contains(':')) {
                    # Block the host's own IPv6 address and its on-link prefix.
                    $result.Add("$($address.IPAddress)/128")
                    $result.Add((ConvertTo-NetworkCidr -IPAddress $address.IPAddress -PrefixLength ([int]$address.PrefixLength)))
                } else {
                    # Block the host's own IPv4 address even if it is not RFC1918.
                    $result.Add("$($address.IPAddress)/32")
                    if ($address.PrefixLength -le 30) {
                        # RFC1918 networks are already covered by broad private ranges.
                        # Add non-RFC1918 on-link networks as explicit local LANs.
                        $cidr = ConvertTo-NetworkCidr -IPAddress $address.IPAddress -PrefixLength ([int]$address.PrefixLength)
                        if (-not (Test-PrivateCidr $cidr)) { $result.Add($cidr) }
                    }
                }
            } catch {
                Write-Verbose $(if ($script:UseChinese) { "无法计算 $($address.IPAddress) 的局域网前缀：$($_.Exception.Message)" } else { "Could not derive LAN prefix for $($address.IPAddress): $($_.Exception.Message)" })
            }
        }
    }
    return @($result | Select-Object -Unique)
}

function Get-InternetOnlyBlockedCidrs {
    $cfg = Get-VMConfig
    $cidrs = @(
        '10.0.0.0/8',
        '172.16.0.0/12',
        '192.168.0.0/16',
        '169.254.0.0/16',
        '127.0.0.0/8',
        '0.0.0.0/8',
        '224.0.0.0/4',
        '255.255.255.255/32',
        'fc00::/7',
        'fe80::/10',
        'ff00::/8',
        '::1/128'
    )
    $cidrs += @(Get-DetectedHostLanCidrs)
    $cidrs += @($cfg.ExtraBlockedCidrs)
    return @($cidrs | Where-Object { $_ } | Select-Object -Unique)
}

function ConvertTo-NormalizedAclRemoteAddress {
    param([Parameter(Mandatory=$true)][string]$Address)

    $value = $Address.Trim()
    if ([string]::IsNullOrWhiteSpace($value)) {
        throw $(Get-UiText 'Cannot normalize an empty Hyper-V ACL RemoteAddress.' 'Hyper-V ACL 的远程地址为空，无法规范化。')
    }

    $parts = $value.Split('/', 2)
    $ip = [System.Net.IPAddress]::Parse($parts[0])
    $maxPrefix = $ip.GetAddressBytes().Length * 8

    if ($parts.Count -eq 2) {
        $prefix = 0
        if (-not [int]::TryParse($parts[1], [ref]$prefix)) {
            throw $(if ($script:UseChinese) { "ACL 地址 $Address 的前缀长度无效。" } else { "Invalid ACL prefix length: $Address" })
        }
    } else {
        # Hyper-V omits /32 and /128 when displaying a single-host address.
        $prefix = $maxPrefix
    }

    if ($prefix -lt 0 -or $prefix -gt $maxPrefix) {
        throw $(if ($script:UseChinese) { "ACL 地址 $Address 的前缀长度无效。" } else { "Invalid ACL prefix length: $Address" })
    }

    return "$($ip.ToString().ToLowerInvariant())/$prefix"
}

function Test-AclRemoteAddressEqual {
    param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Actual,
        [Parameter(Mandatory=$true)][string]$Expected
    )

    $ip = $null
    if (-not [Net.IPAddress]::TryParse($Actual.Split('/', 2)[0], [ref]$ip)) { return $false }
    return ((ConvertTo-NormalizedAclRemoteAddress -Address $Actual) -eq
            (ConvertTo-NormalizedAclRemoteAddress -Address $Expected))
}

function Remove-ManagedVMNetworkAcl {
    $cfg = Get-VMConfig
    if (-not (Get-Command Remove-VMNetworkAdapterAcl -ErrorAction SilentlyContinue)) {
        throw $(Get-UiText 'Remove-VMNetworkAdapterAcl is unavailable in this Hyper-V module.' '当前 Hyper-V 模块没有 Remove-VMNetworkAdapterAcl 命令。')
    }

    $tracked = @($cfg.ManagedAclRules)
    if ($tracked.Count -eq 0) { return }

    # This Hyper-V module exposes RemoteAddress (not RemoteIPAddress) on
    # VMNetworkAdapterAclSetting. Remove by the actual returned CIM object.
    $current = @(Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction Stop)
    foreach ($rule in $tracked) {
        $matches = @($current | Where-Object {
            (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected ([string]$rule.RemoteIPAddress)) -and
            ([string]$_.Direction -eq 'Outbound') -and
            ([string]$_.Action -eq [string]$rule.Action)
        })
        foreach ($item in $matches) {
            Remove-VMNetworkAdapterAcl -InputObject $item -Confirm:$false -ErrorAction Stop
        }
    }

    Set-ManagerConfigProperty -Name 'ManagedAclRules' -Value ([object[]]@())
    Save-Config
}

function Apply-InternetOnlyVMNetworkAcl {
    $cfg = Get-VMConfig
    $required = @('Add-VMNetworkAdapterAcl','Get-VMNetworkAdapterAcl','Remove-VMNetworkAdapterAcl')
    foreach ($cmd in $required) {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
            throw $(if ($script:UseChinese) { "找不到必需的 Hyper-V ACL 命令 $cmd。" } else { "Required Hyper-V ACL command '$cmd' is unavailable." })
        }
    }

    $adapter = Get-VMNetworkAdapter -VMName $cfg.VMName | Select-Object -First 1
    if (-not $adapter) { throw $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 没有虚拟网卡。" } else { "No virtual network adapter found on $($cfg.VMName)." }) }

    $gatewayCidr = "$($cfg.Gateway)/32"
    $blocked = @(Get-InternetOnlyBlockedCidrs | Where-Object { $_ -ne $gatewayCidr })

    $desired = New-Object System.Collections.Generic.List[object]
    $desired.Add([pscustomobject]@{
        RemoteIPAddress = $gatewayCidr
        Action = 'Allow'
    })
    foreach ($cidr in $blocked) {
        $desired.Add([pscustomobject]@{
            RemoteIPAddress = [string]$cidr
            Action = 'Deny'
        })
    }

    # Reconcile in place instead of delete/recreate. Hyper-V can
    # report 0x800700B7 when a port ACL setting is re-applied while an
    # identical Ethernet Switch Port ACL Settings object already exists.
    $current = @(Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction Stop)
    $trackedNow = New-Object System.Collections.Generic.List[object]

    foreach ($rule in $desired) {
        $matches = @($current | Where-Object {
            (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected ([string]$rule.RemoteIPAddress)) -and
            ([string]$_.Direction -eq 'Outbound') -and
            ([string]$_.Action -eq [string]$rule.Action)
        })

        if ($matches.Count -eq 0) {
            Add-VMNetworkAdapterAcl -VMName $cfg.VMName `
                -RemoteIPAddress ([string]$rule.RemoteIPAddress) `
                -Direction Outbound -Action ([string]$rule.Action) `
                -ErrorAction Stop | Out-Null

            # Verify each newly created rule before proceeding.
            $verify = @(Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction Stop)
            $matches = @($verify | Where-Object {
                (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected ([string]$rule.RemoteIPAddress)) -and
                ([string]$_.Direction -eq 'Outbound') -and
                ([string]$_.Action -eq [string]$rule.Action)
            })
            if ($matches.Count -eq 0) {
                throw $(if ($script:UseChinese) { "Hyper-V 未返回刚添加的 ACL：$($rule.Action) $($rule.RemoteIPAddress)。" } else { "Hyper-V did not return the newly added ACL: $($rule.Action) $($rule.RemoteIPAddress)" })
            }
            $current = $verify
        }

        # Existing exact matches are adopted; never add a duplicate.
        $trackedNow.Add($rule)
    }

    # Remove only stale rules previously recorded by this manager.
    $oldTracked = @($cfg.ManagedAclRules)
    foreach ($old in $oldTracked) {
        $stillDesired = @($desired | Where-Object {
            ([string]$_.RemoteIPAddress -eq [string]$old.RemoteIPAddress) -and
            ([string]$_.Action -eq [string]$old.Action)
        }).Count -gt 0
        if (-not $stillDesired) {
            $stale = @(Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction Stop |
                Where-Object {
                    (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected ([string]$old.RemoteIPAddress)) -and
                    ([string]$_.Direction -eq 'Outbound') -and
                    ([string]$_.Action -eq [string]$old.Action)
                })
            foreach ($item in $stale) {
                Remove-VMNetworkAdapterAcl -InputObject $item -Confirm:$false -ErrorAction Stop
            }
        }
    }

    $managedRuleArray = [object[]]$trackedNow.ToArray()
    Set-ManagerConfigProperty -Name 'ManagedAclRules' -Value $managedRuleArray
    Save-Config

    Write-Host ''
    Write-Host $(Get-UiText 'Hyper-V Internet-only ACL verified.' '已验证 Hyper-V 仅互联网 ACL。') -ForegroundColor Green
    Write-Host $(if ($script:UseChinese) { "已放行的 NAT 网关：$gatewayCidr" } else { "Allowed NAT gateway: $gatewayCidr" })
    Write-Host $(if ($script:UseChinese) { "已验证的 ACL 条目：$($trackedNow.Count)" } else { "Verified ACL entries: $($trackedNow.Count)" })
    Write-Host $(Get-UiText 'Blocked destination ranges:' '已阻止的目标范围：')
    $blocked | ForEach-Object { Write-Host $(if ($script:UseChinese) { "  拒绝  $_" } else { "  DENY  $_" }) }
    Write-Host $(if ($script:UseChinese) { "  允许  $gatewayCidr（NAT 网关的更精确地址例外）" } else { "  ALLOW $gatewayCidr (more-specific NAT gateway exception)" })
    Write-Warning $(Get-UiText 'Hyper-V ACLs filter VM virtual-NIC traffic outside the guest OS. They do not prevent access to private networks through a public proxy/VPN/relay.' 'Hyper-V ACL 在客户机系统之外过滤虚拟网卡流量。通过公共代理、VPN 或中继访问私网仍需另行控制。')
}

function Show-VMNetworkAclStatus {
    $cfg = Get-VMConfig
    Write-Host $(Get-UiText 'Hyper-V VM network adapter ACLs:' 'Hyper-V 虚拟网卡 ACL：') -ForegroundColor Cyan
    $acl = @(Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction SilentlyContinue)
    if ($acl.Count -eq 0) {
        Write-Host $(Get-UiText 'No VM network adapter ACL entries found.' '虚拟网卡没有 ACL 条目。') -ForegroundColor Yellow
    } else {
        # Format-List * reveals the actual properties exposed by this host's
        # Hyper-V module without assuming RemoteIPAddress exists.
        $acl | Format-List -Property (Get-UiDisplayField Direction, Action, LocalAddress, LocalAddressType, RemoteAddress, RemoteAddressType, MeteredMegabytes)
    }
    Write-Host $(if ($script:UseChinese) { "管理器跟踪的 ACL 条目：$(@($cfg.ManagedAclRules).Count)" } else { "Manager-tracked ACL entries: $(@($cfg.ManagedAclRules).Count)" })
    Write-Host $(if ($script:UseChinese) { "检测到的宿主局域网前缀：$((Get-DetectedHostLanCidrs) -join '、')" } else { "Detected host LAN prefixes: $((Get-DetectedHostLanCidrs) -join ', ')" })
    Write-Host $(if ($script:UseChinese) { "额外阻止的 CIDR：$($cfg.ExtraBlockedCidrs -join '、')" } else { "Additional blocked CIDRs: $($cfg.ExtraBlockedCidrs -join ', ')" })
}

function Add-NetworkPreflightResult {
    param(
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Results,
        [Parameter(Mandatory=$true)][ValidateSet('PASS','WARN','FAIL')][string]$Status,
        [Parameter(Mandatory=$true)][string]$Check,
        [Parameter(Mandatory=$true)][string]$Details
    )

    [void]$Results.Add([pscustomobject]@{
        Status  = $Status
        Check   = $Check
        Details = $Details
    })
}

function Assert-NatAddressing {
    param($cfg)

    $subnetParts = ([string]$cfg.Subnet).Split('/')
    if ($subnetParts.Count -ne 2) { throw $(if ($script:UseChinese) { "NAT 子网 CIDR 无效：$($cfg.Subnet)。" } else { "Invalid NAT subnet CIDR '$($cfg.Subnet)'." }) }

    $subnetPrefix = 0
    if (-not [int]::TryParse($subnetParts[1], [ref]$subnetPrefix) -or $subnetPrefix -lt 1 -or $subnetPrefix -gt 30) {
        throw $(if ($script:UseChinese) { "NAT 前缀应为 /1 到 /30，实际为 /$($subnetParts[1])。" } else { "NAT prefix must be between /1 and /30; found '$($subnetParts[1])'." })
    }
    if ([int]$cfg.PrefixLength -ne $subnetPrefix) {
        throw $(if ($script:UseChinese) { "配置的前缀长度 $($cfg.PrefixLength) 与子网前缀 $subnetPrefix 不一致。" } else { "Configured PrefixLength ($($cfg.PrefixLength)) does not match subnet CIDR ($subnetPrefix)." })
    }
    if (-not (Test-PrivateCidr -Cidr $cfg.Subnet)) {
        throw $(if ($script:UseChinese) { "NAT 子网 $($cfg.Subnet) 超出 RFC 1918 私有地址范围。" } else { "NAT subnet '$($cfg.Subnet)' is not wholly inside RFC1918 private address space." })
    }

    $subnetRange = Get-CidrRange -Cidr $cfg.Subnet
    $gatewayNumber = Convert-IPv4ToUInt32 -Address ([string]$cfg.Gateway)
    $guestNumber = Convert-IPv4ToUInt32 -Address ([string]$cfg.GuestIP)

    if ($gatewayNumber -le $subnetRange.Start -or $gatewayNumber -ge $subnetRange.End) {
        throw $(if ($script:UseChinese) { "网关 $($cfg.Gateway) 超出 $($cfg.Subnet) 的可用主机地址范围。" } else { "Gateway '$($cfg.Gateway)' is outside the usable host range of '$($cfg.Subnet)'." })
    }
    if ($guestNumber -le $subnetRange.Start -or $guestNumber -ge $subnetRange.End) {
        throw $(if ($script:UseChinese) { "客户机 IP $($cfg.GuestIP) 超出 $($cfg.Subnet) 的可用主机地址范围。" } else { "Guest IP '$($cfg.GuestIP)' is outside the usable host range of '$($cfg.Subnet)'." })
    }
    if ($gatewayNumber -eq $guestNumber) {
        throw $(Get-UiText 'Guest IP and NAT gateway must be different addresses.' '客户机 IP 与 NAT 网关必须使用不同地址。')
    }

    if ((Convert-UInt32ToIPv4 $subnetRange.Start) -ne $subnetParts[0]) {
        throw $(Get-UiText 'Specify the network address in the NAT subnet CIDR.' '请在 NAT 子网 CIDR 中填写网络地址。')
    }
}

function Test-NetworkPreflight {
    [CmdletBinding()]
    param([switch]$RequireRunningVM, $AclAdapter)

    $cfg = Get-VMConfig
    $results = New-Object System.Collections.Generic.List[object]
    $vm = $null
    $adapter = $null
    $switch = $null
    $nat = $null
    $missingDeny = @()

    # Required command availability.
    $requiredCommands = @(
        'Get-VM','Get-VMSwitch','Get-VMNetworkAdapter',
        'Get-NetNat','Get-NetIPAddress','Get-NetFirewallRule'
    )
    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') {
        $requiredCommands += @('Get-VMNetworkAdapterAcl')
    }
    $missingCommands = @($requiredCommands | Where-Object {
        -not (Get-Command $_ -ErrorAction SilentlyContinue)
    })
    if ($missingCommands.Count -eq 0) {
        Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Required cmdlets' '必需的 PowerShell 命令') $(Get-UiText 'Required Hyper-V and networking cmdlets are available.' '必需的 Hyper-V 和网络管理命令均可用。')
    } else {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Required cmdlets' '必需的 PowerShell 命令') ($(Get-UiText 'Missing: ' "缺少：") + ($missingCommands -join ', '))
    }

    # VM state.
    try {
        $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
        if ($vm.State -eq 'Running') {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Virtual machine' '虚拟机') $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 已在运行。" } else { "VM '$($cfg.VMName)' exists and is running." })
        } elseif ($RequireRunningVM) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Virtual machine' '虚拟机') $(if ($script:UseChinese) { "虚拟机当前状态为 $(Get-UiDisplayValue $vm.State)。请先启动虚拟机，再应用客户机网络配置。" } else { "VM state is '$($vm.State)'; start it before applying the guest profile." })
        } else {
            Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'Virtual machine' '虚拟机') $(if ($script:UseChinese) { "虚拟机当前状态为 $(Get-UiDisplayValue $vm.State)。PowerShell Direct 检查需要虚拟机处于运行状态。" } else { "VM exists but state is '$($vm.State)'. PowerShell Direct checks require it to be running." })
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Virtual machine' '虚拟机') $_.Exception.Message
    }

    # Internal virtual switch.
    try {
        $switch = Get-VMSwitch -Name $cfg.VMSwitchName -ErrorAction Stop
        if ([string]$switch.SwitchType -eq 'Internal') {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Internal switch' '内部虚拟交换机') $(if ($script:UseChinese) { "交换机 $($cfg.VMSwitchName) 已存在，类型为内部。" } else { "Switch '$($cfg.VMSwitchName)' exists and is Internal." })
        } else {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Internal switch' '内部虚拟交换机') $(if ($script:UseChinese) { "交换机 $($cfg.VMSwitchName) 的类型为 $($switch.SwitchType)，预期为内部。" } else { "Switch '$($cfg.VMSwitchName)' has type '$($switch.SwitchType)', expected Internal." })
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Internal switch' '内部虚拟交换机') $_.Exception.Message
    }

    # VM adapter attachment.
    if ($vm) {
        try {
            $adapters = @(Get-VMNetworkAdapter -VMName $cfg.VMName -ErrorAction Stop)
            if ($adapters.Count -eq 0) {
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'VM network adapter' '虚拟机网卡') $(Get-UiText 'No virtual network adapter was found.' '未找到虚拟网卡。')
            } else {
                $adapter = if ($AclAdapter) { $AclAdapter } else { $adapters | Select-Object -First 1 }
                if ([string]$adapter.SwitchName -eq $cfg.VMSwitchName) {
                    Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'VM network adapter' '虚拟机网卡') $(if ($script:UseChinese) { "网卡 $($adapter.Name) 已连接到 $($cfg.VMSwitchName)。" } else { "Adapter '$($adapter.Name)' is connected to '$($cfg.VMSwitchName)'." })
                } else {
                    Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'VM network adapter' '虚拟机网卡') $(if ($script:UseChinese) { "网卡连接到了 $($adapter.SwitchName)，预期连接到 $($cfg.VMSwitchName)。" } else { "Adapter is connected to '$($adapter.SwitchName)', expected '$($cfg.VMSwitchName)'." })
                }
                if ($adapters.Count -gt 1) {
                    Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'VM network adapter count' '虚拟网卡数量') $(if ($script:UseChinese) { "检测到 $($adapters.Count) 张网卡。管理器会配置客户机中的首张活动网卡。" } else { "Found $($adapters.Count) adapters; the manager's guest profile configures the first active guest adapter." })
                }
            }
        } catch {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'VM network adapter' '虚拟机网卡') $_.Exception.Message
        }
    }

    # NAT object and prefix.
    try {
        $allNats = @(Get-NetNat -ErrorAction Stop)
        $matchingNat = @($allNats | Where-Object { $_.Name -eq $cfg.NatName })
        $otherNats = @($allNats | Where-Object { $_.Name -ne $cfg.NatName })

        if ($matchingNat.Count -eq 0) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'WinNAT object' 'WinNAT 对象') $(if ($script:UseChinese) { "未找到 NAT $($cfg.NatName)。" } else { "NAT '$($cfg.NatName)' was not found." })
        } elseif ([string]$matchingNat[0].InternalIPInterfaceAddressPrefix -ne [string]$cfg.Subnet) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'WinNAT prefix' 'WinNAT 前缀') $(if ($script:UseChinese) { "NAT 前缀为 $($matchingNat[0].InternalIPInterfaceAddressPrefix)，配置的子网为 $($cfg.Subnet)。" } else { "NAT prefix is '$($matchingNat[0].InternalIPInterfaceAddressPrefix)', configured subnet is '$($cfg.Subnet)'." })
        } else {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'WinNAT object' 'WinNAT 对象') $(if ($script:UseChinese) { "NAT $($cfg.NatName) 已存在，前缀为 $($cfg.Subnet)。" } else { "NAT '$($cfg.NatName)' exists with prefix '$($cfg.Subnet)'." })
        }

        if ($otherNats.Count -gt 0) {
            $otherNames = @($otherNats | ForEach-Object { "$($_.Name):$($_.InternalIPInterfaceAddressPrefix)" })
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'WinNAT exclusivity' 'WinNAT 独占性') ($(Get-UiText 'Other WinNAT objects are present: ' "检测到其他 WinNAT：") + ($otherNames -join '; ') + $(Get-UiText '. This manager will not alter them.' '。请先核实这些对象的用途和网段。'))
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'WinNAT object' 'WinNAT 对象') $_.Exception.Message
    }

    # Validate subnet, prefix, gateway and guest address.
    try {
        Assert-NatAddressing $cfg
        Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'IPv4 addressing' 'IPv4 地址配置') $(if ($script:UseChinese) { "子网 $($cfg.Subnet)、网关 $($cfg.Gateway) 和客户机 IP $($cfg.GuestIP) 配置一致。" } else { "Subnet $($cfg.Subnet), gateway $($cfg.Gateway), guest IP $($cfg.GuestIP) are internally consistent." })
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'IPv4 addressing' 'IPv4 地址配置') $_.Exception.Message
    }

    # Host overlap and duplicate guest-IP checks.
    try {
        if (Test-SubnetOverlapWithHost -Cidr $cfg.Subnet) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'NAT subnet overlap' 'NAT 子网重叠检查') $(if ($script:UseChinese) { "NAT 子网 $($cfg.Subnet) 与活动的宿主 IPv4 网络重叠。" } else { "NAT subnet '$($cfg.Subnet)' overlaps an active host IPv4 network." })
        } else {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'NAT subnet overlap' 'NAT 子网重叠检查') $(if ($script:UseChinese) { "NAT 子网 $($cfg.Subnet) 与已检测到的宿主 IPv4 网络互不重叠。" } else { "NAT subnet '$($cfg.Subnet)' does not overlap detected host IPv4 networks." })
        }

        $duplicateHostIP = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq [string]$cfg.GuestIP })
        if ($duplicateHostIP.Count -gt 0) {
            $aliases = @($duplicateHostIP | ForEach-Object { $_.InterfaceAlias } | Select-Object -Unique)
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Guest IP conflict' '客户机 IP 冲突检查') $(if ($script:UseChinese) { "客户机 IP $($cfg.GuestIP) 已被宿主接口 $($aliases -join '、') 使用。" } else { "Guest IP $($cfg.GuestIP) is already assigned on the host interface(s): $($aliases -join ', ')." })
        } else {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Guest IP conflict' '客户机 IP 冲突检查') $(if ($script:UseChinese) { "客户机 IP $($cfg.GuestIP) 在宿主接口上可用。" } else { "Guest IP $($cfg.GuestIP) is not assigned to a host interface." })
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'NAT subnet overlap' 'NAT 子网重叠检查') $_.Exception.Message
    }

    # Host-side gateway address on the internal vEthernet interface.
    try {
        $hostAlias = "vEthernet ($($cfg.VMSwitchName))"
        $gatewayOnHost = @(Get-NetIPAddress -InterfaceAlias $hostAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq [string]$cfg.Gateway })
        if ($gatewayOnHost.Count -eq 0) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host NAT gateway interface' '宿主 NAT 网关接口') $(if ($script:UseChinese) { "接口 $hostAlias 未配置网关地址 $($cfg.Gateway)。" } else { "Gateway $($cfg.Gateway) is not assigned to '$hostAlias'." })
        } elseif ([int]$gatewayOnHost[0].PrefixLength -ne [int]$cfg.PrefixLength) {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host NAT gateway prefix' '宿主 NAT 网关前缀') $(if ($script:UseChinese) { "宿主网关前缀为 /$($gatewayOnHost[0].PrefixLength)，预期为 /$($cfg.PrefixLength)。" } else { "Host gateway prefix is /$($gatewayOnHost[0].PrefixLength), expected /$($cfg.PrefixLength)." })
        } else {
            Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Host NAT gateway interface' '宿主 NAT 网关接口') $(if ($script:UseChinese) { "接口 $hostAlias 已配置 $($cfg.Gateway)/$($cfg.PrefixLength)。" } else { "$hostAlias owns $($cfg.Gateway)/$($cfg.PrefixLength)." })
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host NAT gateway interface' '宿主 NAT 网关接口') $_.Exception.Message
    }

    # DNS server syntax. Reachability is checked later from the guest.
    try {
        $dnsServers = @($cfg.DnsServers | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
        if ($dnsServers.Count -eq 0) {
            throw $(Get-UiText 'No DNS servers are configured.' '尚未配置 DNS 服务器。')
        }
        $invalidDns = @()
        foreach ($dns in $dnsServers) {
            try {
                [void][System.Net.IPAddress]::Parse($dns)
            } catch {
                $invalidDns += $dns
            }
        }
        if ($invalidDns.Count -gt 0) {
            throw ($(Get-UiText 'Invalid DNS IP address(es): ' "DNS 服务器 IP 无效：") + ($invalidDns -join ', '))
        }
        Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'DNS parameters' 'DNS 参数') ($(Get-UiText 'DNS server IPs are syntactically valid: ' "DNS 服务器地址格式有效：") + ($dnsServers -join ', ') + $(Get-UiText '. Actual resolution will be tested after configuration.' '。配置后将测试实际解析。'))
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'DNS parameters' 'DNS 参数') $_.Exception.Message
    }

    # Check the IPv4/IPv6 block-list calculation before touching the guest.
    try {
        $blocked4 = @(Get-PrivateRangesExceptSubnet -ExcludeCidr $cfg.Subnet)
        $blocked6 = @('fc00::/7','fe80::/10') + @(Get-GuestIPv6LanPrefixes)
        foreach ($range in $blocked6) {
            [void](ConvertTo-NormalizedAclRemoteAddress -Address ([string]$range))
        }
        Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Guest firewall range calculation' '客户机防火墙地址范围') $(if ($script:UseChinese) { "已计算 $($blocked4.Count) 个 IPv4 排除范围和 $($blocked6.Count) 个 IPv6 阻止范围。" } else { "Calculated $($blocked4.Count) IPv4 exclusion ranges and $($blocked6.Count) IPv6 block ranges." })
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Guest firewall range calculation' '客户机防火墙地址范围') $_.Exception.Message
    }

    # Host inbound firewall rule.
    try {
        if ($cfg.HostInboundBlock) {
            $hostRule = @(Get-NetFirewallRule -Name $script:HostRuleName -ErrorAction SilentlyContinue)
            if ($hostRule.Count -eq 0) {
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host inbound firewall' '宿主入站防火墙') $(if ($script:UseChinese) { "配置要求启用宿主入站拦截，但找不到规则 $($script:HostRuleName)。" } else { "Configuration says enabled, but rule '$($script:HostRuleName)' was not found." })
            } elseif (-not ($hostRule | Where-Object {
                $_.Enabled -eq $true -and $_.Direction -eq 'Inbound' -and $_.Action -eq 'Block'
            })) {
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host inbound firewall' '宿主入站防火墙') $(Get-UiText 'The managed host inbound rule exists but is not enabled as an inbound Block rule.' '宿主入站规则已存在，请确认其已启用且动作为阻止。')
            } else {
                Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Host inbound firewall' '宿主入站防火墙') $(Get-UiText 'Managed host inbound Block rule is enabled.' '管理器的宿主入站阻止规则已启用。')
            }
        } else {
            Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'Host inbound firewall' '宿主入站防火墙') $(Get-UiText 'Host inbound block is disabled in manager configuration.' '管理器配置已关闭宿主入站拦截。')
        }
    } catch {
        Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Host inbound firewall' '宿主入站防火墙') $_.Exception.Message
    }

    # Hyper-V ACL completeness for InternetOnlyNAT.
    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') {
        try {
            $actualAcl = @(if ($AclAdapter) {
                Get-VMNetworkAdapterAcl -VMNetworkAdapter $AclAdapter -ErrorAction Stop
            } else {
                Get-VMNetworkAdapterAcl -VMName $cfg.VMName -ErrorAction Stop
            })
            $gatewayCidr = "$($cfg.Gateway)/32"
            $desiredAcl = New-Object System.Collections.Generic.List[object]
            $desiredAcl.Add([pscustomobject]@{ RemoteAddress = $gatewayCidr; Action = 'Allow' })

            $blockedCidrs = @(Get-InternetOnlyBlockedCidrs)
            foreach ($cidr in $blockedCidrs) {
                if (Test-AclRemoteAddressEqual -Actual ([string]$cidr) -Expected $gatewayCidr) {
                    continue
                }
                $desiredAcl.Add([pscustomobject]@{ RemoteAddress = [string]$cidr; Action = 'Deny' })
            }

            $missingAcl = New-Object System.Collections.Generic.List[string]
            $missingDenyCandidates = @()
            $duplicateAcl = New-Object System.Collections.Generic.List[string]
            foreach ($rule in $desiredAcl) {
                $matches = @($actualAcl | Where-Object {
                    (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected ([string]$rule.RemoteAddress)) -and
                    ([string]$_.Direction -eq 'Outbound') -and
                    ([string]$_.Action -eq [string]$rule.Action)
                })
                if ($matches.Count -eq 0) {
                    $missingAcl.Add($(if ($script:UseChinese) { "$(Get-UiDisplayValue $rule.Action) $($rule.RemoteAddress)" } else { "$($rule.Action) $($rule.RemoteAddress)" }))
                    if ($rule.Action -eq 'Deny') { $missingDenyCandidates += [string]$rule.RemoteAddress }
                } elseif ($matches.Count -gt 1) {
                    $duplicateAcl.Add($(if ($script:UseChinese) { "$(Get-UiDisplayValue $rule.Action) $($rule.RemoteAddress) ×$($matches.Count)" } else { "$($rule.Action) $($rule.RemoteAddress) x$($matches.Count)" }))
                }
            }

            $unexpectedAllows = @($actualAcl | Where-Object {
                ([string]$_.Direction -eq 'Outbound') -and
                ([string]$_.Action -eq 'Allow') -and
                -not (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected $gatewayCidr)
            })
            $gatewayDenies = @($actualAcl | Where-Object {
                ([string]$_.Direction -eq 'Outbound') -and
                ([string]$_.Action -eq 'Deny') -and
                (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteAddress) -Expected $gatewayCidr)
            })

            if ($missingAcl.Count -gt 0) {
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Hyper-V Internet-only ACL' 'Hyper-V 仅互联网 ACL') ($(Get-UiText 'Missing: ' "缺少：") + ($missingAcl -join '; '))
            } else {
                Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Hyper-V Internet-only ACL' 'Hyper-V 仅互联网 ACL') $(if ($script:UseChinese) { "必需的 $($desiredAcl.Count) 条出站 ACL 均已存在。" } else { "All $($desiredAcl.Count) required outbound ACL entries are present." })
            }
            if ($duplicateAcl.Count -gt 0) {
                Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'Hyper-V ACL duplicates' 'Hyper-V ACL 重复规则') ($duplicateAcl -join '; ')
            }
            if ($unexpectedAllows.Count -gt 0) {
                $allowList = @($unexpectedAllows | ForEach-Object { $_.RemoteAddress })
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Unexpected outbound Allow ACL' '意外的出站放行 ACL') ($(Get-UiText 'Unmanaged outbound Allow entries exist: ' "检测到未受管理的出站放行规则：") + ($allowList -join ', '))
            }
            if ($gatewayDenies.Count -gt 0) {
                Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'NAT gateway ACL conflict' 'NAT 网关 ACL 冲突') $(if ($script:UseChinese) { "NAT 网关 $gatewayCidr 同时匹配一条拒绝规则。" } else { "A Deny rule also matches the NAT gateway $gatewayCidr." })
            }
            if ($missingAcl.Count -eq $missingDenyCandidates.Count) {
                $missingDeny = @($missingDenyCandidates | Sort-Object -Unique)
            }
        } catch {
            Add-NetworkPreflightResult $results 'FAIL' $(Get-UiText 'Hyper-V Internet-only ACL' 'Hyper-V 仅互联网 ACL') $_.Exception.Message
        }
    } else {
        Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'Hyper-V Internet-only ACL' 'Hyper-V 仅互联网 ACL') $(if ($script:UseChinese) { "当前网络模式为 $(Get-UiDisplayValue $cfg.NetworkMode)，跳过仅互联网 ACL 完整性检查。" } else { "Current mode is '$($cfg.NetworkMode)'; Internet-only ACL completeness check is not applicable." })
    }

    if (-not $cfg.GuestLanBlock) {
        Add-NetworkPreflightResult $results 'WARN' $(Get-UiText 'Guest firewall second layer' '客户机防火墙附加防护') $(Get-UiText 'Guest LAN egress rules are not currently recorded as applied. The profile operation will install them; Hyper-V ACL remains the external enforcement layer in InternetOnlyNAT.' '配置中尚无客户机局域网出站规则已应用的记录。应用客户机网络配置时会安装规则。仅互联网模式由 Hyper-V ACL 在客户机之外执行限制。')
    } else {
        Add-NetworkPreflightResult $results 'PASS' $(Get-UiText 'Guest firewall second layer' '客户机防火墙附加防护') $(Get-UiText 'Manager records the guest-side LAN egress profile as applied.' '管理器记录显示已应用客户机局域网出站规则。')
    }

    Add-NetworkPreflightResult $results 'WARN' 'PowerShell Direct' $(Get-UiText 'The credential-based PowerShell Direct handshake is tested immediately before any guest changes.' '修改客户机配置前，将使用客户机凭据测试 PowerShell Direct 连接。')
    $items = @($results.ToArray())
    $failCount = @($items | Where-Object { $_.Status -eq 'FAIL' }).Count
    $warnCount = @($items | Where-Object { $_.Status -eq 'WARN' }).Count

    return [pscustomobject]@{
        Passed       = ($failCount -eq 0)
        FailureCount = $failCount
        WarningCount = $warnCount
        Results      = $items
        RepairableMissingDeny = @(if ($failCount -eq 1) { $missingDeny })
    }
}

function Show-NetworkPreflight {
    [CmdletBinding()]
    param([switch]$RequireRunningVM, $Report)

    Write-Host ''
    Write-Host $(Get-UiText 'Read-only network preflight (no configuration changes will be made).' '正在执行只读网络预检。') -ForegroundColor Cyan
    if (-not $Report) { $Report = Test-NetworkPreflight -RequireRunningVM:$RequireRunningVM }
    $report.Results | Format-Table -Property (Get-UiDisplayField Status, Check, Details) -Wrap -AutoSize | Out-Host

    if ($report.FailureCount -gt 0) {
        Write-Host $(if ($script:UseChinese) { "预检未通过，有 $($report.FailureCount) 项失败、$($report.WarningCount) 项警告。" } else { "Preflight result: FAILED ($($report.FailureCount) failure(s), $($report.WarningCount) warning(s))." }) -ForegroundColor Red
        return $false
    }

    Write-Host $(if ($script:UseChinese) { "预检已通过，有 $($report.WarningCount) 项警告。" } else { "Preflight result: PASSED (0 failures, $($report.WarningCount) warning(s))." }) -ForegroundColor Green
    return $true
}

function Get-GuestIPv6LanPrefixes {
    $items = Get-NetIPAddress -AddressFamily IPv6 -ErrorAction SilentlyContinue |
        Where-Object {
            $_.AddressState -eq 'Preferred' -and
            $_.InterfaceAlias -notmatch 'Loopback|vEthernet|Teredo|isatap|6to4' -and
            $_.IPAddress -notmatch '^(fe80:|fc|fd|::1)'
        }
    $out = @()
    foreach ($item in $items) {
        if ($item.PrefixLength -ge 1 -and $item.PrefixLength -le 128) {
            $out += "$($item.IPAddress)/$($item.PrefixLength)"
        }
    }
    return @($out | Select-Object -Unique)
}

function Apply-GuestNetworkProfile {
    $uiChinese = $script:UseChinese
    $cfg = Get-VMConfig
    $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
    if ($vm.State -ne 'Running') {
        throw $(Get-UiText 'Start the VM and complete Windows installation before applying guest network rules.' '请先启动虚拟机并完成 Windows 安装，再应用客户机网络规则。')
    }
    if ($cfg.NetworkMode -notin @('InternetOnlyNAT','RestrictedNAT','NAT')) {
        throw $(Get-UiText 'Guest NAT network profile requires Internet Only NAT, Restricted NAT, or NAT mode.' '客户机 NAT 网络配置适用于仅互联网 NAT、受限 NAT 或普通 NAT 模式。')
    }

    if (-not (Show-NetworkPreflight -RequireRunningVM)) {
        throw $(Get-UiText 'Network preflight reported failures. No guest settings were changed.' '网络预检未通过，客户机配置未修改。')
    }

    Write-Host ''
    Write-Host $(Get-UiText 'PowerShell Direct will configure the guest NIC and guest firewall.' '将通过 PowerShell Direct 配置客户机网卡和防火墙。') -ForegroundColor Cyan
    Write-Host $(Get-UiText 'Enter a local guest administrator account (not a host account).' '请输入客户机本地管理员账户。') -ForegroundColor Yellow
    $cred = Get-Credential -Message $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 的客户机管理员" } else { "Guest administrator for $($cfg.VMName)" })

    # Verify PowerShell Direct and enumerate the guest NIC before making changes.
    try {
        $guestProbe = Invoke-Command -VMName $cfg.VMName -Credential $cred -ErrorAction Stop -ScriptBlock {
            $usableAdapters = @(Get-NetAdapter | Where-Object { $_.Status -ne 'Disabled' } |
                Sort-Object ifIndex)
            if ($usableAdapters.Count -eq 0) {
                throw $(if ($using:uiChinese) { 'PowerShell Direct 已连接，但客户机没有可用网卡。' } else { 'PowerShell Direct connected, but the guest has no usable network adapter.' })
            }
            [pscustomobject]@{
                ComputerName = $env:COMPUTERNAME
                AdapterCount = $usableAdapters.Count
                Adapters = (($usableAdapters | ForEach-Object { "$($_.Name) [$($_.Status)]" }) -join ', ')
            }
        }
        if (-not $guestProbe -or [int]$guestProbe.AdapterCount -lt 1) {
            throw $(Get-UiText 'Guest preflight did not return a usable network adapter.' '客户机预检未找到可用的网卡。')
        }
        Write-Host $(Get-UiText 'PowerShell Direct preflight: PASS' 'PowerShell Direct 预检通过。') -ForegroundColor Green
        $guestProbe | Format-List -Property (Get-UiDisplayField ComputerName, AdapterCount, Adapters) | Out-Host
    } catch {
        throw $(if ($script:UseChinese) { "PowerShell Direct 预检失败，客户机配置未修改。详情：$($_.Exception.Message)" } else { "PowerShell Direct preflight failed. No guest settings were changed. Details: $($_.Exception.Message)" })
    }

    $blocked4 = @(Get-PrivateRangesExceptSubnet -ExcludeCidr $cfg.Subnet)
    $blocked6 = @('fc00::/7','fe80::/10') + @(Get-GuestIPv6LanPrefixes)

    $scriptBlock = {
        param($GuestIP,$PrefixLength,$Gateway,$DnsServers,$BlockedIPv4Csv,$BlockedIPv6Csv)

        $ErrorActionPreference = 'Stop'
        $BlockedIPv4 = @($BlockedIPv4Csv -split ';' | Where-Object { $_ })
        $BlockedIPv6 = @($BlockedIPv6Csv -split ';' | Where-Object { $_ })
        $nic = Get-NetAdapter | Where-Object { $_.Status -ne 'Disabled' } |
            Sort-Object ifIndex | Select-Object -First 1
        if (-not $nic) { throw $(if ($using:uiChinese) { '客户机没有可用的网卡。' } else { 'No usable network adapter found in guest.' }) }

        Set-NetIPInterface -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -Dhcp Disabled
        Get-NetRoute -InterfaceIndex $nic.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
        Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -notlike '169.254.*' } |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue

        $already = Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq $GuestIP }
        if (-not $already) {
            New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $GuestIP `
                -PrefixLength $PrefixLength -DefaultGateway $Gateway | Out-Null
        }
        $DnsServerList = @($DnsServers -split ';' | Where-Object { $_ })
        if ($DnsServerList.Count -eq 0) { throw $(if ($using:uiChinese) { '应用客户机配置时未提供 DNS 服务器。' } else { 'No DNS servers were supplied to the guest profile.' }) }
        Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $DnsServerList

        Get-NetFirewallRule -Group 'App-Isolation-Guest-Egress' -ErrorAction SilentlyContinue |
            Remove-NetFirewallRule

        if ($BlockedIPv4.Count -gt 0) {
            New-NetFirewallRule -DisplayName $(if ($using:uiChinese) { '应用隔离：阻止访问 NAT 子网以外的私有 IPv4 地址' } else { 'App Isolation - Block private IPv4 except NAT subnet' }) `
                -Group 'App-Isolation-Guest-Egress' -Direction Outbound -Action Block `
                -RemoteAddress $BlockedIPv4 -Profile Any -Enabled True | Out-Null
        }
        if ($BlockedIPv6.Count -gt 0) {
            New-NetFirewallRule -DisplayName $(if ($using:uiChinese) { '应用隔离：阻止访问本地 IPv6 地址范围' } else { 'App Isolation - Block local IPv6 ranges' }) `
                -Group 'App-Isolation-Guest-Egress' -Direction Outbound -Action Block `
                -RemoteAddress $BlockedIPv6 -Profile Any -Enabled True | Out-Null
        }

        [pscustomobject]@{
            Adapter = $nic.Name
            IPv4 = $GuestIP
            Gateway = $Gateway
            DNS = ($DnsServers -join ', ')
            BlockedIPv4Ranges = $BlockedIPv4.Count
            BlockedIPv6Ranges = $BlockedIPv6.Count
        }
    }

    $result = Invoke-Command -VMName $cfg.VMName -Credential $cred `
        -ScriptBlock $scriptBlock `
        -ArgumentList @(
            $cfg.GuestIP,
            [int]$cfg.PrefixLength,
            $cfg.Gateway,
            ([string]($cfg.DnsServers -join ';')),
            ([string]($blocked4 -join ';')),
            ([string]($blocked6 -join ';'))
        )
    $result | Format-List -Property (Get-UiDisplayField Adapter, IPv4, Gateway, DNS, BlockedIPv4Ranges, BlockedIPv6Ranges)
    Write-Host ''
    Write-Warning $(Get-UiText 'Guest egress rules are defense-in-depth only. Guest administrators can change them.' '客户机出站规则提供附加防护，客户机管理员可以修改这些规则。')
    $cfg.GuestLanBlock = $true
    Save-Config
}

function Remove-GuestNetworkProfile {
    $cfg = Get-VMConfig
    $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
    if ($vm.State -ne 'Running') { throw $(Get-UiText 'Start the VM first.' '请先启动虚拟机。') }
    $cred = Get-Credential -Message $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 的客户机管理员" } else { "Guest administrator for $($cfg.VMName)" })
    Invoke-Command -VMName $cfg.VMName -Credential $cred -ScriptBlock {
        Get-NetFirewallRule -Group 'App-Isolation-Guest-Egress' -ErrorAction SilentlyContinue |
            Remove-NetFirewallRule
    }
    $cfg.GuestLanBlock = $false
    Save-Config
}

function Show-FirewallStatus {
    $cfg = Get-VMConfig
    Write-Host $(Get-UiText 'Host firewall rules:' '宿主防火墙规则：') -ForegroundColor Cyan
    Get-NetFirewallRule -Group $script:HostRuleGroup -ErrorAction SilentlyContinue |
        Format-Table -Property (Get-UiDisplayField DisplayName, Enabled, Direction, Action, Profile) -AutoSize
    Write-Host ''
    Write-Host $(if ($script:UseChinese) { "配置的宿主入站拦截：$(Get-UiDisplayValue $cfg.HostInboundBlock)" } else { "Configured host inbound block: $($cfg.HostInboundBlock)" })
    Write-Host $(if ($script:UseChinese) { "配置的客户机局域网拦截：$(Get-UiDisplayValue $cfg.GuestLanBlock)" } else { "Configured guest LAN block:    $($cfg.GuestLanBlock)" })
    Write-Host $(if ($script:UseChinese) { "网络模式：$(Get-UiDisplayValue $cfg.NetworkMode)" } else { "Network mode:                  $($cfg.NetworkMode)" })
    Write-Host ''
    Show-VMNetworkAclStatus
    Write-Host ''
    Write-Host $(Get-UiText 'Guest firewall state is an optional second layer; Hyper-V ACL is enforced outside the guest OS.' '客户机防火墙提供可选的附加保护，Hyper-V ACL 在客户机系统之外执行限制。')
}

# ------------------------------ Network management ------------------------------

function Ensure-InternalNat {
    $cfg = Get-VMConfig
    Assert-NatAddressing $cfg
    if (Test-SubnetOverlapWithHost $cfg.Subnet) {
        throw $(if ($script:UseChinese) { "NAT 子网 $($cfg.Subnet) 与活动宿主网络重叠。请选择其他子网。" } else { "NAT subnet $($cfg.Subnet) overlaps an active host network. Choose another subnet." })
    }

    $existingNats = @(Get-NetNat -ErrorAction Stop)
    $sameNat = $existingNats | Where-Object {
        $_.Name -eq $cfg.NatName -and
        $_.InternalIPInterfaceAddressPrefix -eq $cfg.Subnet
    }

    if ($existingNats.Count -gt 0 -and ($existingNats.Count -ne 1 -or -not $sameNat)) {
        $details = ($existingNats | ForEach-Object {
            "$($_.Name): $($_.InternalIPInterfaceAddressPrefix)"
        }) -join '; '
        throw $(if ($script:UseChinese) { "检测到其他 WinNAT（$details）。Windows WinNAT 通常仅支持一个内部 NAT 前缀，请核实当前配置。" } else { "Another WinNAT exists ($details). Windows WinNAT generally supports one internal NAT prefix. This script will not remove or modify it." })
    }

    $sw = Get-VMSwitch -Name $cfg.VMSwitchName -ErrorAction SilentlyContinue
    if (-not $sw) {
        New-VMSwitch -Name $cfg.VMSwitchName -SwitchType Internal | Out-Null
    } elseif ($sw.SwitchType -ne 'Internal') {
        throw $(if ($script:UseChinese) { "交换机 $($cfg.VMSwitchName) 已存在，但类型不是内部。" } else { "Switch '$($cfg.VMSwitchName)' exists but is not Internal." })
    }

    $alias = "vEthernet ($($cfg.VMSwitchName))"
    $ipExists = Get-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -eq $cfg.Gateway }
    if (-not $ipExists) {
        New-NetIPAddress -InterfaceAlias $alias -IPAddress $cfg.Gateway `
            -PrefixLength ([int]$cfg.PrefixLength) | Out-Null
    }

    if (-not $sameNat) {
        New-NetNat -Name $cfg.NatName `
            -InternalIPInterfaceAddressPrefix $cfg.Subnet | Out-Null
    }
}

function Connect-VMAdapterIfNeeded {
    param(
        [Parameter(Mandatory=$true)][string]$VMName,
        [Parameter(Mandatory=$true)][string]$SwitchName
    )

    $adapter = Get-VMNetworkAdapter -VMName $VMName | Select-Object -First 1
    if (-not $adapter) {
        throw $(if ($script:UseChinese) { "虚拟机 $VMName 没有虚拟网卡。" } else { "No virtual network adapter found on VM '$VMName'." })
    }

    if ([string]$adapter.SwitchName -eq $SwitchName) {
        Write-Host $(if ($script:UseChinese) { "虚拟网卡已连接到 $SwitchName。" } else { "VM adapter is already connected to '$SwitchName'; skipping reconnect." })
        return
    }

    Connect-VMNetworkAdapter -VMName $VMName -SwitchName $SwitchName -ErrorAction Stop
}

function Set-VMNetworkMode {
    param([ValidateSet('InternetOnlyNAT','RestrictedNAT','NAT','External','Disconnected')][string]$Mode)
    $cfg = Get-VMConfig
    $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop

    switch ($Mode) {
        'InternetOnlyNAT' {
            Ensure-InternalNat
            Connect-VMAdapterIfNeeded -VMName $cfg.VMName -SwitchName $cfg.VMSwitchName
            Set-HostInboundBlock -Enable $true
            Apply-InternetOnlyVMNetworkAcl
            $cfg.NetworkMode = 'InternetOnlyNAT'
            Save-Config
            Write-Host $(Get-UiText 'Internet Only NAT selected: Internet allowed; LAN/private destinations blocked by Hyper-V VM NIC ACL.' '已选择仅互联网 NAT。允许访问互联网，Hyper-V 虚拟网卡 ACL 会阻止访问局域网和私网。') -ForegroundColor Green
            if ($vm.State -eq 'Running') {
                if (Read-YesNo $(Get-UiText 'Configure guest static IP and optional guest-side firewall layer now?' '现在配置客户机静态 IP 和可选的客户机防火墙规则吗？') $true) {
                    Apply-GuestNetworkProfile
                }
            } else {
                Write-Warning $(Get-UiText 'After Windows setup, start the VM and use Firewall > Apply guest network profile to set its static IP/DNS. Hyper-V ACL is already active.' 'Hyper-V ACL 已生效。完成 Windows 安装后，请启动虚拟机，在防火墙菜单应用客户机网络配置以设置静态 IP 和 DNS。')
            }
        }
        'RestrictedNAT' {
            Remove-ManagedVMNetworkAcl
            Ensure-InternalNat
            Connect-VMAdapterIfNeeded -VMName $cfg.VMName -SwitchName $cfg.VMSwitchName
            Set-HostInboundBlock -Enable $true
            $cfg.NetworkMode = 'RestrictedNAT'
            Save-Config
            Write-Host $(Get-UiText 'Restricted NAT selected. LAN blocking depends on guest firewall rules.' '已选择受限 NAT。局域网拦截依赖客户机防火墙规则。') -ForegroundColor Green
            if ($vm.State -eq 'Running') {
                if (Read-YesNo $(Get-UiText 'Apply guest static IP + LAN egress firewall profile now?' '现在配置客户机静态 IP 和局域网出站防火墙规则吗？') $true) {
                    Apply-GuestNetworkProfile
                }
            } else {
                Write-Warning $(Get-UiText 'After Windows is installed and the VM is running, use Firewall > Apply guest network profile.' '完成 Windows 安装并启动虚拟机后，请在防火墙菜单应用客户机网络配置。')
            }
        }
        'NAT' {
            Remove-ManagedVMNetworkAcl
            Ensure-InternalNat
            Connect-VMAdapterIfNeeded -VMName $cfg.VMName -SwitchName $cfg.VMSwitchName
            Set-HostInboundBlock -Enable $true
            $cfg.NetworkMode = 'NAT'
            Save-Config
            if ($cfg.GuestLanBlock) {
                if ($vm.State -eq 'Running') {
                    if (Read-YesNo $(Get-UiText 'Remove guest-side LAN egress block rules?' '删除客户机局域网出站拦截规则吗？') $true) {
                        Remove-GuestNetworkProfile
                    }
                } else {
                    Write-Warning $(Get-UiText 'Guest LAN block rules may still be present. Start the VM and use Firewall > Remove guest LAN egress rules if you want unrestricted private-network access.' '客户机可能仍有局域网拦截规则。如需访问私网，请启动虚拟机并在防火墙菜单删除客户机局域网出站规则。')
                }
            }
            Write-Warning $(Get-UiText 'NAT mode permits private-network destinations unless guest firewall rules remain enabled.' '普通 NAT 允许访问私网。客户机防火墙规则仍可限制此访问。')
        }
        'External' {
            $external = @(Get-VMSwitch | Where-Object { $_.SwitchType -eq 'External' })
            if ($external.Count -eq 0) { throw $(Get-UiText 'No External virtual switch exists. Create one in Hyper-V Manager first.' '未找到外部虚拟交换机。请先在 Hyper-V 管理器中创建一个。') }
            for ($i=0; $i -lt $external.Count; $i++) {
                Write-Host "[$($i+1)] $($external[$i].Name)"
            }
            $choice = Read-Int $(Get-UiText 'Select external switch number' '选择外部虚拟交换机编号') 1 1 $external.Count
            Write-Warning $(Get-UiText 'External mode puts the VM directly on the selected LAN. Internet-only ACL rules will be removed.' '外部网络模式会将虚拟机直接接入所选局域网，并移除仅互联网 ACL 规则。')
            if (-not (Read-YesNo $(Get-UiText 'Continue with less-isolated External networking?' '确认切换到隔离级别较低的外部网络吗？') $false)) { return }
            if ($cfg.GuestLanBlock -and $vm.State -ne 'Running') {
                throw $(Get-UiText 'Guest LAN block is configured. Start the VM first so the manager can remove NAT-specific guest rules and switch the guest NIC to DHCP safely.' '客户机已配置局域网拦截。请先启动虚拟机，以便删除客户机的 NAT 专用规则并安全切换到 DHCP。')
            }
            Remove-ManagedVMNetworkAcl
            Connect-VMAdapterIfNeeded -VMName $cfg.VMName -SwitchName $external[$choice-1].Name
            if ($vm.State -eq 'Running') {
                $cred = Get-Credential -Message $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 的客户机管理员" } else { "Guest administrator for $($cfg.VMName)" })
                Invoke-Command -VMName $cfg.VMName -Credential $cred -ScriptBlock {
                    Get-NetFirewallRule -Group 'App-Isolation-Guest-Egress' -ErrorAction SilentlyContinue |
                        Remove-NetFirewallRule
                    $nic = Get-NetAdapter | Where-Object { $_.Status -ne 'Disabled' } |
                        Sort-Object ifIndex | Select-Object -First 1
                    if ($nic) {
                        Set-NetIPInterface -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -Dhcp Enabled
                        Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ResetServerAddresses
                    }
                }
            } else {
                Write-Warning $(Get-UiText 'VM is off. On next boot, configure the guest NIC for DHCP and remove any old App-Isolation-Guest-Egress rules before use.' '虚拟机已关机。下次启动后，请将客户机网卡设为 DHCP，并清理旧的 App-Isolation-Guest-Egress 规则。')
            }
            $cfg.GuestLanBlock = $false
            $cfg.NetworkMode = 'External'
            Save-Config
            Write-Warning $(Get-UiText 'Host inbound block based on the NAT subnet does not provide equivalent protection in External mode.' '基于 NAT 子网的宿主入站拦截仅适用于 NAT 场景。外部模式需要单独评估入站保护。')
        }
        'Disconnected' {
            Remove-ManagedVMNetworkAcl
            Disconnect-VMNetworkAdapter -VMName $cfg.VMName
            $cfg.NetworkMode = 'Disconnected'
            Save-Config
            Write-Host $(Get-UiText 'VM network adapter disconnected.' '虚拟网卡已断开。') -ForegroundColor Green
        }
    }

    # NIC guard flags are configured during initial VM creation. Do not call
    # Set-VMNetworkAdapter after ACL updates: on some Hyper-V builds this
    # re-applies the port ACL feature and can raise 0x800700B7.
}

function Show-NetworkMenu {
    while ($true) {
        $cfg = Get-VMConfig
        Write-Header $(if ($script:UseChinese) { "网络管理 · $($cfg.VMName)" } else { "Network management - $($cfg.VMName)" })
        Write-Host $(if ($script:UseChinese) { "当前模式：$(Get-UiDisplayValue $cfg.NetworkMode)" } else { "Current mode: $($cfg.NetworkMode)" })
        Write-Host $(if ($script:UseChinese) { "内部交换机：$($cfg.VMSwitchName)" } else { "Internal switch: $($cfg.VMSwitchName)" })
        Write-Host $(if ($script:UseChinese) { "NAT 子网：$($cfg.Subnet)" } else { "NAT subnet:      $($cfg.Subnet)" })
        Write-Host ''
        Write-Host $(Get-UiText '[1] Internet Only NAT (recommended: Internet allowed, LAN blocked by Hyper-V ACL)' '[1] 仅互联网 NAT（推荐，Hyper-V ACL 拦截局域网）')
        Write-Host $(Get-UiText '[2] Restricted NAT (guest firewall-based LAN block)' '[2] 受限 NAT（由客户机防火墙拦截局域网）')
        Write-Host $(Get-UiText '[3] NAT Internet (LAN destinations allowed)' '[3] 普通 NAT（允许访问局域网）')
        Write-Host $(Get-UiText '[4] External switch (direct LAN access; confirmation required)' '[4] 外部交换机（直连局域网，需确认）')
        Write-Host $(Get-UiText '[5] Disconnect network' '[5] 断开网络')
        Write-Host $(Get-UiText '[6] Edit NAT subnet / gateway / guest IP / DNS' '[6] 修改 NAT 子网、网关、客户机 IP 和 DNS')
        Write-Host $(Get-UiText '[7] Edit additional blocked LAN CIDRs' '[7] 修改额外拦截的局域网 CIDR')
        Write-Host $(Get-UiText '[8] Re-apply current network mode' '[8] 重新应用当前网络模式')
        Write-Host $(Get-UiText '[9] Run read-only network preflight' '[9] 运行只读网络预检')
        Write-Host $(Get-UiText '[0] Back' '[0] 返回')
        $choice = Read-Host $(Get-UiText 'Select' '请选择')
        try {
            switch ($choice) {
                '1' { Set-VMNetworkMode 'InternetOnlyNAT'; Pause-Menu }
                '2' { Set-VMNetworkMode 'RestrictedNAT'; Pause-Menu }
                '3' { Set-VMNetworkMode 'NAT'; Pause-Menu }
                '4' { Set-VMNetworkMode 'External'; Pause-Menu }
                '5' { Set-VMNetworkMode 'Disconnected'; Pause-Menu }
                '6' {
                    $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
                    if ($vm.State -ne 'Off') { throw $(Get-UiText 'Shut down the VM before changing its NAT subnet.' '请先关闭虚拟机，再修改 NAT 子网。') }
                    if (-not (Read-YesNo $(Get-UiText 'Recreate this manager NAT network? The VM will be disconnected briefly.' '重建此管理器的 NAT 网络吗？虚拟机网络会短暂断开。') $false)) { break }

                    $candidate = $cfg.PSObject.Copy()
                    $candidate.Subnet = Read-Text $(Get-UiText 'NAT subnet CIDR' 'NAT 子网 CIDR') $cfg.Subnet
                    $candidate.PrefixLength = [int](($candidate.Subnet -split '/', 2)[1])
                    $candidate.Gateway = Read-Text $(Get-UiText 'Host NAT gateway IP' '宿主 NAT 网关 IP') $cfg.Gateway
                    $candidate.GuestIP = Read-Text $(Get-UiText 'Guest static IP' '客户机静态 IP') $cfg.GuestIP
                    $dns = Read-Text $(Get-UiText 'DNS servers (comma separated)' 'DNS 服务器（用英文逗号分隔）') ($cfg.DnsServers -join ',')
                    $candidate.DnsServers = @($dns.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    Assert-NatAddressing $candidate
                    if ($candidate.DnsServers.Count -eq 0) {
                        throw $(Get-UiText 'Specify at least one DNS server.' '请至少指定一个 DNS 服务器。')
                    }
                    foreach ($server in $candidate.DnsServers) { [void][Net.IPAddress]::Parse($server) }
                    if (Test-SubnetOverlapWithHost $candidate.Subnet) {
                        throw $(Get-UiText 'The proposed subnet overlaps an active host network.' '新子网与活动宿主网络重叠。')
                    }

                    $nats = @(Get-NetNat -ErrorAction Stop)
                    $ownedNat = $nats | Where-Object { $_.Name -eq $cfg.NatName -and $_.InternalIPInterfaceAddressPrefix -eq $cfg.Subnet }
                    if ($nats.Count -gt 0 -and ($nats.Count -ne 1 -or -not $ownedNat)) {
                        throw $(Get-UiText 'Existing WinNAT configuration does not match this manager.' '现有 WinNAT 与当前管理器配置不匹配。')
                    }
                    if ($ownedNat -and $candidate.Subnet -ne $cfg.Subnet) {
                        Remove-NetNat -Name $cfg.NatName -Confirm:$false
                    }
                    if ($candidate.Gateway -ne $cfg.Gateway -or $candidate.PrefixLength -ne $cfg.PrefixLength) {
                        $alias = "vEthernet ($($cfg.VMSwitchName))"
                        Get-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                            Where-Object { $_.IPAddress -eq $cfg.Gateway -and $_.PrefixLength -eq $cfg.PrefixLength } |
                            Remove-NetIPAddress -Confirm:$false -ErrorAction Stop
                    }
                    $script:Config = $candidate
                    $cfg = $candidate
                    Ensure-InternalNat
                    Set-HostInboundBlock -Enable $true
                    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') { Apply-InternetOnlyVMNetworkAcl }
                    Write-Warning $(Get-UiText 'NAT recreated. Re-apply the guest network profile after starting Windows. Checkpoint guest network configuration if needed.' 'NAT 网络已重建。启动 Windows 后请重新应用客户机网络配置，需要时可创建检查点。')
                    Pause-Menu
                }
                '7' {
                    Write-Host $(Get-UiText 'Detected host LAN prefixes:' '检测到的宿主局域网前缀：') -ForegroundColor Cyan
                    Get-DetectedHostLanCidrs | ForEach-Object { Write-Host "  $_" }
                    Write-Host $(if ($script:UseChinese) { "当前额外拦截的 CIDR：$($cfg.ExtraBlockedCidrs -join '、')" } else { "Current additional CIDRs: $($cfg.ExtraBlockedCidrs -join ', ')" })
                    $raw = Read-Host $(if ($script:UseChinese) { "输入要额外拦截的 CIDR（英文逗号分隔，直接回车清空）[$($cfg.ExtraBlockedCidrs -join ',')]" } else { "Additional CIDRs to block (comma separated; press Enter to clear) [$($cfg.ExtraBlockedCidrs -join ',')]" })
                    $newCidrs = @()
                    if ([string]::IsNullOrWhiteSpace($raw)) {
                        $cfg.ExtraBlockedCidrs = @()
                    } else {
                        foreach ($entry in ($raw -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
                            $parts = $entry.Split('/')
                            if ($parts.Count -ne 2) { throw $(if ($script:UseChinese) { "无效的 CIDR：$entry" } else { "Invalid CIDR: $entry" }) }
                            $parsedIP = [System.Net.IPAddress]::Parse($parts[0])
                            $prefix = [int]$parts[1]
                            if ($prefix -lt 1 -or $prefix -gt ($parsedIP.GetAddressBytes().Length * 8)) {
                                throw $(if ($script:UseChinese) { "CIDR 前缀无效：$entry。前缀 0 会拦截所有互联网目标。" } else { "Invalid CIDR prefix: $entry. Prefix 0 would block all Internet destinations." })
                            }
                            $newCidrs += $entry
                        }
                    }
                    $cfg.ExtraBlockedCidrs = @($newCidrs | Select-Object -Unique)
                    Save-Config
                    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') { Apply-InternetOnlyVMNetworkAcl }
                    Write-Host $(Get-UiText 'Additional blocked CIDRs saved.' '已保存额外拦截的 CIDR。') -ForegroundColor Green
                    Pause-Menu
                }
                '8' { Set-VMNetworkMode $cfg.NetworkMode; Pause-Menu }
                '9' { [void](Show-NetworkPreflight); Pause-Menu }
                '0' { return }
                default { Write-Warning $(Get-UiText 'Invalid choice.' '选项无效。'); Pause-Menu }
            }
        } catch {
            Write-Host $(if ($script:UseChinese) { "网络操作失败：$($_.Exception.Message)" } else { "Network operation failed: $($_.Exception.Message)" }) -ForegroundColor Red
            if ($_.InvocationInfo -and $_.InvocationInfo.PositionMessage) {
                Write-Host $_.InvocationInfo.PositionMessage -ForegroundColor DarkYellow
            }
            if ($_.ScriptStackTrace) {
                Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
            }
            Pause-Menu
        }
    }
}

function Show-FirewallMenu {
    while ($true) {
        Write-Header $(Get-UiText 'Firewall management' '防火墙管理')
        Show-FirewallStatus
        Write-Host ''
        Write-Host $(Get-UiText '[1] Enable host inbound block (VM subnet -> host addresses) [default]' '[1] 启用宿主入站拦截（虚拟机子网到宿主地址，默认）')
        Write-Host $(Get-UiText '[2] Disable host inbound block' '[2] 禁用宿主入站拦截')
        Write-Host $(Get-UiText '[3] Apply guest network profile (static IP + guest-side LAN block)' '[3] 应用客户机网络配置（静态 IP 和局域网拦截）')
        Write-Host $(Get-UiText '[4] Remove guest LAN egress rules' '[4] 移除客户机局域网出站规则')
        Write-Host $(Get-UiText '[5] Show firewall and Hyper-V ACL status' '[5] 查看防火墙和 Hyper-V ACL 状态')
        Write-Host $(Get-UiText '[6] Apply Hyper-V Internet-only ACL' '[6] 应用 Hyper-V 仅互联网 ACL')
        Write-Host $(Get-UiText '[7] Remove manager-created Hyper-V ACL rules' '[7] 移除管理器跟踪的 Hyper-V ACL 规则')
        Write-Host $(Get-UiText '[0] Back' '[0] 返回')
        $choice = Read-Host $(Get-UiText 'Select' '请选择')
        try {
            switch ($choice) {
                '1' { Set-HostInboundBlock -Enable $true; Write-Host $(Get-UiText 'Host inbound block enabled.' '已启用宿主入站拦截。') -ForegroundColor Green; Pause-Menu }
                '2' {
                    if (Read-YesNo $(Get-UiText 'This weakens host protection. Disable host inbound block?' '禁用宿主入站拦截会降低防护，确认继续吗？') $false) {
                        Set-HostInboundBlock -Enable $false
                    }
                    Pause-Menu
                }
                '3' { Apply-GuestNetworkProfile; Pause-Menu }
                '4' {
                    if (Read-YesNo $(Get-UiText 'Remove guest-side LAN egress blocks?' '移除客户机局域网出站拦截吗？') $false) {
                        Remove-GuestNetworkProfile
                    }
                    Pause-Menu
                }
                '5' { Show-FirewallStatus; Pause-Menu }
                '6' {
                    Apply-InternetOnlyVMNetworkAcl
                    $cfg = Get-VMConfig
                    $cfg.NetworkMode = 'InternetOnlyNAT'
                    Save-Config
                    Pause-Menu
                }
                '7' {
                    if (Read-YesNo $(Get-UiText 'Remove only ACL rules created and tracked by this manager?' '移除此管理器跟踪的 ACL 规则吗？') $false) {
                        Remove-ManagedVMNetworkAcl
                    }
                    Pause-Menu
                }
                '0' { return }
                default { Write-Warning $(Get-UiText 'Invalid choice.' '选项无效。'); Pause-Menu }
            }
        } catch {
            Write-Host $(if ($script:UseChinese) { "防火墙操作失败：$($_.Exception.Message)" } else { "Firewall operation failed: $($_.Exception.Message)" }) -ForegroundColor Red
            if ($_.InvocationInfo -and $_.InvocationInfo.PositionMessage) {
                Write-Host $_.InvocationInfo.PositionMessage -ForegroundColor DarkYellow
            }
            if ($_.ScriptStackTrace) {
                Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
            }
            Pause-Menu
        }
    }
}

# ------------------------------ VM creation / resources ------------------------------

function New-IsolationVM {
    Require-HyperV
    $cfg = Get-VMConfig

    if ([int]$cfg.VCPU -lt 2) {
        throw $(Get-UiText 'Windows 11 requires at least 2 vCPUs. Update VCPU in App-Isolation.config.json and restart the manager.' 'Windows 11 至少需要 2 个虚拟 CPU。请修改 App-Isolation.config.json 中的 VCPU 后重新启动管理器。')
    }
    if (Get-VM -Name $cfg.VMName -ErrorAction SilentlyContinue) {
        throw $(if ($script:UseChinese) { "虚拟机 $($cfg.VMName) 已存在。" } else { "VM '$($cfg.VMName)' already exists." })
    }
    if (-not $cfg.IsoPath -or -not (Test-Path -LiteralPath $cfg.IsoPath -PathType Leaf)) {
        Select-IsoFile
    }
    if (-not (Test-Path -LiteralPath $cfg.IsoPath -PathType Leaf)) {
        throw $(Get-UiText 'A valid Windows ISO is required.' '请选择有效的 Windows 安装 ISO。')
    }
    if (-not (Test-Path -LiteralPath $cfg.Root)) {
        New-Item -ItemType Directory -Path $cfg.Root -Force | Out-Null
    }

    $vmPath = Join-Path $cfg.Root 'VM'
    $diskDir = Join-Path $cfg.Root 'Disks'
    $checkpointDir = Join-Path $cfg.Root 'Checkpoints'
    New-Item -ItemType Directory -Path $vmPath,$diskDir,$checkpointDir -Force | Out-Null

    Ensure-InternalNat

    $vhdPath = Join-Path $diskDir "$($cfg.VMName).vhdx"
    if (Test-Path $vhdPath) { throw $(if ($script:UseChinese) { "VHDX 文件已存在：$vhdPath" } else { "VHDX already exists: $vhdPath" }) }

    New-VHD -Path $vhdPath -SizeBytes ([int64]$cfg.DiskGB * 1GB) -Dynamic | Out-Null

    New-VM -Name $cfg.VMName -Generation 2 -NoVHD `
        -MemoryStartupBytes ([int64]$cfg.StartupGB * 1GB) `
        -Path $vmPath -SwitchName $cfg.VMSwitchName | Out-Null

    Add-VMHardDiskDrive -VMName $cfg.VMName -Path $vhdPath
    Add-VMDvdDrive -VMName $cfg.VMName -Path $cfg.IsoPath

    Set-VMMemory -VMName $cfg.VMName -DynamicMemoryEnabled $true `
        -StartupBytes ([int64]$cfg.StartupGB * 1GB) `
        -MinimumBytes ([int64]$cfg.MinimumGB * 1GB) `
        -MaximumBytes ([int64]$cfg.MaximumGB * 1GB) `
        -Buffer 20

    Set-VMProcessor -VMName $cfg.VMName -Count ([int]$cfg.VCPU) `
        -ExposeVirtualizationExtensions $false

    Set-VMFirmware -VMName $cfg.VMName -EnableSecureBoot On `
        -SecureBootTemplate MicrosoftWindows

    Set-VMKeyProtector -VMName $cfg.VMName -NewLocalKeyProtector
    Enable-VMTPM -VMName $cfg.VMName

    Set-VM -VMName $cfg.VMName `
        -CheckpointType ProductionOnly `
        -AutomaticCheckpointsEnabled $false `
        -SnapshotFileLocation $checkpointDir `
        -AutomaticStartAction Nothing `
        -AutomaticStopAction ShutDown

    $gsi = Get-VMIntegrationService -VMName $cfg.VMName |
        Where-Object { $_.Name -eq 'Guest Service Interface' }
    if ($gsi) {
        Disable-VMIntegrationService -VMName $cfg.VMName -Name 'Guest Service Interface'
    }

    Get-VMNetworkAdapter -VMName $cfg.VMName |
        Set-VMNetworkAdapter -MacAddressSpoofing Off -DhcpGuard On -RouterGuard On

    Set-HostInboundBlock -Enable $true
    Apply-InternetOnlyVMNetworkAcl
    $cfg.NetworkMode = 'InternetOnlyNAT'
    Save-Config

    $dvd = Get-VMDvdDrive -VMName $cfg.VMName
    Set-VMFirmware -VMName $cfg.VMName -FirstBootDevice $dvd

    $cfg.NetworkMode = 'InternetOnlyNAT'
    Save-Config

    Write-Host ''
    Write-Host $(Get-UiText 'VM created successfully.' '虚拟机创建成功。') -ForegroundColor Green
    Write-Host $(if ($script:UseChinese) { "虚拟机：$($cfg.VMName)" } else { "VM:       $($cfg.VMName)" })
    Write-Host $(if ($script:UseChinese) { "安装 ISO：$($cfg.IsoPath)" } else { "ISO:      $($cfg.IsoPath)" })
    Write-Host $(if ($script:UseChinese) { "虚拟硬盘：$vhdPath" } else { "VHDX: $vhdPath" })
    Write-Host $(if ($script:UseChinese) { "动态内存：$($cfg.StartupGB)–$($cfg.MaximumGB) GB" } else { "Memory: $($cfg.StartupGB)-$($cfg.MaximumGB) GB dynamic" })
    Write-Host $(if ($script:UseChinese) { "虚拟 CPU：$($cfg.VCPU)" } else { "CPU:      $($cfg.VCPU) vCPU" })
    Write-Host ''
    Write-Warning $(Get-UiText 'After Windows setup, use Firewall > Apply guest network profile to set guest IP and LAN egress rules.' '完成 Windows 安装后，请在防火墙菜单应用客户机网络配置，设置客户机 IP 和局域网出站规则。')
    Write-Host $(Get-UiText 'Then create a Clean-LTSC checkpoint before installing untrusted software.' '安装不受信任的软件前，请先创建 Clean-LTSC 检查点。')
}

function Get-ReinstallIsoImages {
    param([string]$IsoPath)

    $diskImage = Get-DiskImage -ImagePath $IsoPath
    $mountedHere = -not $diskImage.Attached
    if ($mountedHere) {
        $diskImage = Mount-DiskImage -ImagePath $IsoPath -StorageType ISO -Access ReadOnly -PassThru
    }

    try {
        foreach ($volume in Get-Volume -DiskImage $diskImage) {
            if (-not $volume.DriveLetter) { continue }
            $root = "$($volume.DriveLetter):\"
            $setup = Join-Path $root 'setup.exe'
            $bootImage = Join-Path $root 'sources\boot.wim'
            $efiFolder = Join-Path $root 'efi\boot'
            if (-not (Test-Path -LiteralPath $setup -PathType Leaf) -or
                -not (Test-Path -LiteralPath $bootImage -PathType Leaf) -or
                -not (Test-Path -LiteralPath $efiFolder -PathType Container) -or
                -not (Get-ChildItem -LiteralPath $efiFolder -Filter 'boot*.efi' -File)) {
                continue
            }

            foreach ($name in 'install.wim', 'install.esd') {
                $imagePath = Join-Path $root "sources\$name"
                if (Test-Path -LiteralPath $imagePath -PathType Leaf) {
                    $images = @(Get-WindowsImage -ImagePath $imagePath -ErrorAction Stop)
                    if ($images.Count -eq 0) { throw $(if ($script:UseChinese) { "文件 $name 中没有映像索引。" } else { "No image indexes found in $name." }) }
                    $images | Select-Object @{Name='Source'; Expression={$name}}, ImageIndex, ImageName, ImageDescription
                    return
                }
            }
        }
        throw $(Get-UiText 'The ISO must contain UEFI Windows Setup and sources\install.wim or sources\install.esd on a mounted volume.' 'ISO 必须包含 UEFI Windows 安装程序，以及 sources\install.wim 或 sources\install.esd。')
    } finally {
        if ($mountedHere) {
            Dismount-DiskImage -ImagePath $IsoPath -StorageType ISO | Out-Null
        }
    }
}

function Get-ReinstallVMState {
    param([guid]$VMId, [string]$VMName, [string]$ExpectedDisk = '')

    $vm = Get-VM -Id $VMId
    if ($vm.Name -ne $VMName -or $vm.Generation -ne 2 -or $vm.State -ne 'Off') {
        throw $(if ($script:UseChinese) { "目标必须是原有的第 2 代虚拟机且处于关机状态。当前状态：$(Get-UiDisplayValue $vm.State)。" } else { "The configured VM must retain its identity, be Generation 2, and be Off. Current state: $($vm.State)." })
    }
    if (@(Get-VMSnapshot -VM $vm).Count -gt 0) {
        throw $(Get-UiText 'Resolve all checkpoints and allow pending disk merges to finish before reinstalling.' '请先处理全部检查点，等待磁盘合并完成后再重装。')
    }

    $disks = @(Get-VMHardDiskDrive -VM $vm)
    $dvdDrives = @(Get-VMDvdDrive -VM $vm | Sort-Object ControllerNumber, ControllerLocation)
    if ($ExpectedDisk) {
        if ($disks.Count -ne 1 -or $disks[0].Path -ne $ExpectedDisk -or
            $disks[0].ControllerType -ne 'SCSI' -or $disks[0].ControllerNumber -ne 0 -or
            $disks[0].ControllerLocation -ne 0) {
            throw $(Get-UiText 'The new VHDX is not the sole disk at SCSI 0:0.' '新 VHDX 应是唯一挂载的硬盘，并位于 SCSI 0:0。')
        }
    } else {
        if ($disks.Count -gt 0) {
            $disks | Format-Table -Property (Get-UiDisplayField ControllerType, ControllerNumber, ControllerLocation, Path) | Out-Host
            throw $(Get-UiText 'Detach existing hard disks first so Windows Setup can only access the new system disk.' '请先卸载现有硬盘，确保 Windows 安装程序只能访问新的系统盘。')
        }
        if ($dvdDrives | Where-Object { $_.ControllerNumber -eq 0 -and $_.ControllerLocation -eq 0 }) {
            throw $(Get-UiText 'SCSI 0:0 is occupied by a DVD drive. Move it to another slot before reinstalling.' 'SCSI 0:0 已被 DVD 驱动器占用，请先将它移到其他槽位。')
        }
    }

    $firmware = Get-VMFirmware -VM $vm
    $security = Get-VMSecurity -VM $vm
    $cpu = Get-VMProcessor -VM $vm
    $memory = Get-VMMemory -VM $vm
    if ($firmware.SecureBoot -ne 'On' -or -not $security.TpmEnabled) {
        throw $(Get-UiText 'Windows Setup requires the existing VM to have Secure Boot and virtual TPM enabled.' '请先为现有虚拟机启用安全启动和虚拟 TPM。')
    }
    if ($cpu.Count -lt 2 -or $memory.Startup -lt 4GB) {
        throw $(Get-UiText 'The existing VM needs at least 2 vCPUs and 4 GB of startup memory.' '现有虚拟机需要至少 2 个虚拟 CPU 和 4 GB 启动内存。')
    }

    $network = @(
        foreach ($adapter in Get-VMNetworkAdapter -VM $vm | Sort-Object Id) {
            $switchType = 'Disconnected'
            if ($adapter.SwitchName) {
                $switch = Get-VMSwitch -Id $adapter.SwitchId
                if ($switch.Name -ne $adapter.SwitchName) {
                    throw $(if ($script:UseChinese) { "无法核实网卡 $($adapter.Name) 的虚拟交换机。" } else { "The switch for adapter '$($adapter.Name)' could not be verified." })
                }
                $switchType = [string]$switch.SwitchType
            }
            $acl = @(Get-VMNetworkAdapterAcl -VMNetworkAdapter $adapter |
                Select-Object Direction, Action, LocalAddress, LocalAddressType, RemoteAddress, RemoteAddressType |
                Sort-Object Direction, Action, LocalAddress, LocalAddressType, RemoteAddress, RemoteAddressType)
            $extendedAcl = @(Get-VMNetworkAdapterExtendedAcl -VMNetworkAdapter $adapter |
                Select-Object Direction, Action, LocalIPAddress, RemoteIPAddress, LocalPort, RemotePort,
                    Protocol, Weight, Stateful, IdleSessionTimeout, IsolationID |
                Sort-Object Weight, Direction, Action, LocalIPAddress, RemoteIPAddress, LocalPort, RemotePort,
                    Protocol, Stateful, IdleSessionTimeout, IsolationID)
            [pscustomobject]@{
                Id = $adapter.Id
                Name = $adapter.Name
                SwitchId = $adapter.SwitchId
                SwitchName = $adapter.SwitchName
                SwitchType = $switchType
                MacAddress = $adapter.MacAddress
                MacAddressSpoofing = $adapter.MacAddressSpoofing
                DhcpGuard = $adapter.DhcpGuard
                RouterGuard = $adapter.RouterGuard
                Acl = $acl
                ExtendedAcl = $extendedAcl
            }
        }
    )

    $settings = [pscustomobject]@{
        Firmware = $firmware | Select-Object SecureBoot, SecureBootTemplateId
        Security = $security | Select-Object TpmEnabled, Shielded, KsdEnabled, BindToHostTpm, EncryptStateAndVmMigrationTraffic
        Processor = $cpu | Select-Object Count, Reserve, Maximum, RelativeWeight, ExposeVirtualizationExtensions
        Memory = $memory | Select-Object DynamicMemoryEnabled, Startup, Minimum, Maximum, Buffer, Priority
        Network = $network
    }
    $settingsWithoutStandardAcl = $settings | Select-Object Firmware, Security, Processor, Memory,
        @{Name='Network'; Expression={ @($_.Network | Select-Object * -ExcludeProperty Acl) }}
    [pscustomobject]@{
        VM = $vm
        Settings = $settings
        NonAclSignature = ConvertTo-Json -InputObject $settingsWithoutStandardAcl -Depth 8 -Compress
        SettingsSignature = ConvertTo-Json -InputObject $settings -Depth 8 -Compress
        MediaSignature = ConvertTo-Json -InputObject @($dvdDrives | Select-Object Id, Path, ControllerNumber, ControllerLocation) -Compress
        DvdDrives = $dvdDrives
        BootOrder = @($firmware.BootOrder)
    }
}

function Get-ReinstallAclAdapter {
    param($VM)

    $cfg = Get-VMConfig
    $connected = @(Get-VMNetworkAdapter -VM $VM | Where-Object SwitchName)
    if ($connected.Count -ne 1 -or $connected[0].SwitchName -ne $cfg.VMSwitchName) {
        throw $(Get-UiText 'Internet-only mode requires exactly one connected adapter on the configured internal switch.' '仅互联网模式要求恰好一张网卡已连接，且连接到配置的内部交换机。')
    }
    $connected[0]
}

function Invoke-ReinstallNetworkPreflight {
    param($Initial)

    $cfg = Get-VMConfig
    $adapter = Get-ReinstallAclAdapter -VM $Initial.VM
    $report = Test-NetworkPreflight -AclAdapter $adapter
    if (Show-NetworkPreflight -Report $report) { return $Initial }
    if ($report.RepairableMissingDeny.Count -eq 0) {
        throw $(Get-UiText 'Internet-only network preflight failed. Fix the reported failures before reinstalling.' '仅互联网网络预检未通过。请先处理报告中的失败项，再重装。')
    }

    Write-Host $(if ($script:UseChinese) { "虚拟机 $($Initial.VM.Name) 的网卡 $($adapter.Name) 缺少以下出站拒绝规则：" } else { "Missing outbound Deny rules for adapter '$($adapter.Name)' on VM '$($Initial.VM.Name)':" }) -ForegroundColor Yellow
    foreach ($cidr in $report.RepairableMissingDeny) { Write-Host $(if ($script:UseChinese) { "  拒绝  $cidr" } else { "  Deny  $cidr" }) }
    if (-not (Read-YesNo $(Get-UiText 'Add only the listed rules and rerun the full preflight?' '仅添加以上规则并重新运行完整预检吗？') $false)) {
        Write-Host $(Get-UiText 'Reinstall cancelled.' '已取消重装。')
        return
    }

    $current = Get-ReinstallVMState -VMId $Initial.VM.Id -VMName $cfg.VMName
    if ($current.SettingsSignature -cne $Initial.SettingsSignature -or $current.MediaSignature -cne $Initial.MediaSignature) {
        throw $(Get-UiText 'VM settings changed during ACL confirmation. Rerun preflight.' '等待 ACL 确认期间虚拟机设置发生变化，请重新预检。')
    }
    $currentAdapter = Get-ReinstallAclAdapter -VM $current.VM
    $freshReport = Test-NetworkPreflight -AclAdapter $currentAdapter
    if ($freshReport.Passed) { return $current }
    if ($freshReport.RepairableMissingDeny.Count -eq 0 -or
        (Compare-Object -ReferenceObject $report.RepairableMissingDeny -DifferenceObject $freshReport.RepairableMissingDeny)) {
        $null = Show-NetworkPreflight -Report $freshReport
        throw $(Get-UiText 'Preflight changed during ACL confirmation. Review the current report and try again.' '等待 ACL 确认期间预检结果发生变化，请核对当前报告后重试。')
    }

    $tracked = @($cfg.ManagedAclRules)
    $trackingChanged = $false
    try {
        foreach ($cidr in $freshReport.RepairableMissingDeny) {
            Add-VMNetworkAdapterAcl -VMNetworkAdapter $currentAdapter -RemoteIPAddress $cidr -Direction Outbound -Action Deny -Confirm:$false -ErrorAction Stop | Out-Null
            if (-not ($tracked | Where-Object {
                $_.Action -eq 'Deny' -and (Test-AclRemoteAddressEqual -Actual ([string]$_.RemoteIPAddress) -Expected $cidr)
            })) {
                $tracked += [pscustomobject]@{ RemoteIPAddress = $cidr; Action = 'Deny' }
                $trackingChanged = $true
            }
        }
    } finally {
        if ($trackingChanged) {
            Set-ManagerConfigProperty -Name 'ManagedAclRules' -Value $tracked
            Save-Config
        }
    }

    $verified = Get-ReinstallVMState -VMId $Initial.VM.Id -VMName $cfg.VMName
    $verifiedAdapter = Get-ReinstallAclAdapter -VM $verified.VM
    if ($verified.NonAclSignature -cne $current.NonAclSignature -or $verified.MediaSignature -cne $current.MediaSignature -or
        $verifiedAdapter.Id -ne $currentAdapter.Id -or $verifiedAdapter.SwitchId -ne $currentAdapter.SwitchId) {
        throw $(Get-UiText 'Other VM settings changed during ACL repair. Rerun preflight.' '补齐 ACL 期间其他虚拟机设置发生变化，请重新预检。')
    }
    $verifiedReport = Test-NetworkPreflight -AclAdapter $verifiedAdapter
    if (-not (Show-NetworkPreflight -Report $verifiedReport)) {
        throw $(Get-UiText 'Internet-only network preflight still reports failures after ACL repair.' '补齐 ACL 后，预检仍有失败项。')
    }
    return $verified
}

function Invoke-ExistingVMReinstall {
    $cfg = Get-VMConfig
    Write-Header $(Get-UiText 'Reinstall existing VM OS' '重装现有虚拟机的操作系统')
    $matchedVMs = @(Get-VM -Name $cfg.VMName | Where-Object Name -EQ $cfg.VMName)
    if ($matchedVMs.Count -ne 1) { throw $(if ($script:UseChinese) { "无法唯一识别名为 $($cfg.VMName) 的目标虚拟机。" } else { "Cannot identify exactly one configured VM named '$($cfg.VMName)'." }) }
    $vmId = $matchedVMs[0].Id
    $initial = Get-ReinstallVMState -VMId $vmId -VMName $cfg.VMName

    Write-Host $(if ($script:UseChinese) { "虚拟机：$($initial.VM.Name)（$vmId），第 $($initial.VM.Generation) 代，$(Get-UiDisplayValue $initial.VM.State)" } else { "VM: $($initial.VM.Name) ($vmId), Generation $($initial.VM.Generation), $($initial.VM.State)" })
    $initial.Settings.Firmware | Format-List -Property (Get-UiDisplayField SecureBoot, SecureBootTemplateId) | Out-Host
    $initial.Settings.Security | Format-List -Property (Get-UiDisplayField TpmEnabled, Shielded) | Out-Host
    $initial.Settings.Processor | Format-List -Property (Get-UiDisplayField Count) | Out-Host
    $initial.Settings.Memory | Format-List -Property (@(Get-UiDisplayField DynamicMemoryEnabled, Startup, Minimum) + @{Label=$(Get-UiText 'Maximum memory (bytes)' '最大内存（字节）');Expression={$_.Maximum}}) | Out-Host
    $networkFields = (Get-UiDisplayField Name, SwitchName, SwitchType, MacAddress) + @(
        @{Label=$(Get-UiText 'ACLs' 'ACL 规则数'); Expression={$_.Acl.Count}}
        @{Label=$(Get-UiText 'Extended ACLs' '扩展 ACL 规则数'); Expression={$_.ExtendedAcl.Count}}
    )
    $initial.Settings.Network | Format-Table -Property $networkFields -AutoSize | Out-Host

    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') {
        $initial = Invoke-ReinstallNetworkPreflight -Initial $initial
        if (-not $initial) { return }
    }

    $folder = Show-FolderDialog -Description $(Get-UiText 'Choose a folder for the new system VHDX' '选择新系统盘 VHDX 的保存文件夹') -SelectedPath $cfg.Root
    if (-not $folder) { $folder = Read-Text $(Get-UiText 'Existing VHDX destination folder (blank cancels)' '输入现有文件夹作为 VHDX 保存位置（留空取消）') }
    if (-not $folder) { return }
    $folder = Get-Item -LiteralPath $folder
    if ($folder.PSProvider.Name -ne 'FileSystem' -or -not $folder.PSIsContainer) {
        throw $(Get-UiText 'Select an existing file-system folder.' '请选择文件系统中已存在的文件夹。')
    }
    $name = Read-Text $(Get-UiText 'New system disk file name' '新系统盘文件名') (($cfg.VMName -replace '[<>:"/\\|?*\x00-\x1f]', '_') + '-OS.vhdx')
    if ($name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
        [IO.Path]::GetExtension($name) -ne '.vhdx' -or $name -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\.') {
        throw $(Get-UiText 'Enter a valid .vhdx file name without a folder path.' '请输入有效的 .vhdx 文件名，省略文件夹路径。')
    }
    $vhdPath = Join-Path $folder.FullName $name
    if (Test-Path -LiteralPath $vhdPath) { throw $(if ($script:UseChinese) { "目标路径已存在：$vhdPath" } else { "The destination already exists: $vhdPath" }) }
    $sizeGB = Read-Int $(Get-UiText 'Dynamic VHDX maximum size GB' '动态扩展 VHDX 的最大容量（GB）') 128 64 2048

    $isoPath = Show-OpenFileDialog -Title $(Get-UiText 'Select official Microsoft Windows 11 installation ISO' '选择微软官方 Windows 11 安装 ISO') -Filter $(Get-UiText 'ISO image (*.iso)|*.iso' 'ISO 映像 (*.iso)|*.iso')
    if (-not $isoPath) { $isoPath = Read-Text $(Get-UiText 'Official Microsoft installation ISO path' '微软官方安装 ISO 路径') $cfg.IsoPath }
    if (-not $isoPath) { return }
    $iso = Get-Item -LiteralPath $isoPath
    if ($iso.PSProvider.Name -ne 'FileSystem' -or $iso.PSIsContainer -or $iso.Extension -ne '.iso') {
        throw $(Get-UiText 'Select an existing .iso file.' '请选择已存在的 .iso 文件。')
    }
    $isoPath = $iso.FullName
    $images = @(Get-ReinstallIsoImages -IsoPath $isoPath)
    $images | Format-Table -Property (Get-UiDisplayField Source, ImageIndex, ImageName, ImageDescription) -Wrap -AutoSize | Out-Host

    Write-Host $(if ($script:UseChinese) { "新系统盘：$vhdPath（$sizeGB GB，动态扩展，SCSI 0:0）" } else { "New disk: $vhdPath ($sizeGB GB dynamic, SCSI 0:0)" })
    Write-Host $(if ($script:UseChinese) { "安装 ISO：$isoPath" } else { "Setup ISO: $isoPath" })
    if (-not (Read-YesNo $(if ($script:UseChinese) { "为 $($cfg.VMName) 准备新系统盘并启动 Windows 安装吗？" } else { "Provision '$($cfg.VMName)' and start Windows Setup?" }) $false)) { return }

    $ready = Get-ReinstallVMState -VMId $vmId -VMName $cfg.VMName
    if ($ready.SettingsSignature -cne $initial.SettingsSignature -or $ready.MediaSignature -cne $initial.MediaSignature) {
        throw $(Get-UiText 'VM security, resource, network, or DVD settings changed while awaiting confirmation. Review the VM again.' '等待确认期间，虚拟机的安全、资源、网络或 DVD 设置发生变化。请重新核对设置。')
    }
    if ($cfg.NetworkMode -eq 'InternetOnlyNAT') {
        $readyAdapter = Get-ReinstallAclAdapter -VM $ready.VM
        $readyReport = Test-NetworkPreflight -AclAdapter $readyAdapter
        if (-not $readyReport.Passed) {
            $null = Show-NetworkPreflight -Report $readyReport
            throw $(Get-UiText 'Internet-only network preflight changed while awaiting confirmation.' '等待确认期间，仅互联网网络预检结果发生变化。')
        }
    }
    $currentIso = Get-Item -LiteralPath $isoPath
    if ($currentIso.Length -ne $iso.Length -or $currentIso.LastWriteTimeUtc -ne $iso.LastWriteTimeUtc) {
        throw $(Get-UiText 'The ISO changed after inspection. Select and inspect it again.' '检查后 ISO 文件发生变化，请重新选择并检查。')
    }
    if (Test-Path -LiteralPath $vhdPath) { throw $(if ($script:UseChinese) { "目标路径已存在：$vhdPath" } else { "The destination already exists: $vhdPath" }) }

    $vm = $ready.VM
    $originalDvd = $ready.DvdDrives | Where-Object Path -EQ $isoPath | Select-Object -First 1
    if (-not $originalDvd) {
        $originalDvd = $ready.DvdDrives | Where-Object { -not $_.Path } | Select-Object -First 1
    }
    if (-not $originalDvd -and $ready.DvdDrives.Count -eq 1) { $originalDvd = $ready.DvdDrives[0] }

    $previousDvdPath = if ($originalDvd) { $originalDvd.Path }
    $newDisk = $null
    $dvd = $null
    $dvdChanged = $false
    $bootChanged = $false
    try {
        New-VHD -Path $vhdPath -SizeBytes ([int64]$sizeGB * 1GB) -Dynamic | Out-Null
        $newDisk = Add-VMHardDiskDrive -VM $vm -ControllerType SCSI -ControllerNumber 0 -ControllerLocation 0 -Path $vhdPath -Passthru
        if ($originalDvd) {
            $dvd = $originalDvd
            if ($originalDvd.Path -ne $isoPath) {
                $dvdChanged = $true
                $dvd = Set-VMDvdDrive -VMDvdDrive $originalDvd -Path $isoPath -Passthru
            }
        } else {
            $dvd = Add-VMDvdDrive -VM $vm -Path $isoPath -Passthru
        }

        $prepared = Get-ReinstallVMState -VMId $vmId -VMName $cfg.VMName -ExpectedDisk $vhdPath
        if ($prepared.SettingsSignature -cne $initial.SettingsSignature) {
            throw $(Get-UiText 'The existing VM security, compute, NIC, switch, or ACL settings changed during provisioning.' '准备安装介质期间，原虚拟机的安全、计算资源、网卡、交换机或 ACL 设置发生变化。')
        }
        $mountedDvd = $prepared.DvdDrives | Where-Object { $_.Id -eq $dvd.Id -and $_.Path -eq $isoPath }
        if (-not $mountedDvd) { throw $(Get-UiText 'The installation ISO could not be verified on the VM DVD drive.' '无法确认虚拟机 DVD 驱动器已挂载选定的 ISO。') }

        $bootChanged = $true
        Set-VMFirmware -VM $prepared.VM -FirstBootDevice $mountedDvd
        $bootOrder = @((Get-VMFirmware -VM $prepared.VM).BootOrder)
        if ($bootOrder.Count -eq 0 -or -not $bootOrder[0].Device -or $bootOrder[0].Device.Id -ne $mountedDvd.Id) {
            throw $(Get-UiText 'The installation DVD could not be verified as the first boot device.' '无法确认安装 DVD 是第一启动设备。')
        }
    } catch {
        $failure = $_
        $rollbackVM = Get-VM -Id $vmId -ErrorAction SilentlyContinue
        if ($rollbackVM -and $rollbackVM.State -eq 'Off' -and $rollbackVM.Name -eq $cfg.VMName) {
            if ($bootChanged -and $ready.BootOrder.Count -gt 0) {
                try { Set-VMFirmware -VM $rollbackVM -BootOrder $ready.BootOrder }
                catch { Write-Warning $(if ($script:UseChinese) { "无法恢复原启动顺序：$($_.Exception.Message)" } else { "Could not restore the original boot order: $($_.Exception.Message)" }) }
            }
            if ($dvdChanged) {
                try { Set-VMDvdDrive -VMDvdDrive $originalDvd -Path $previousDvdPath }
                catch { Write-Warning $(if ($script:UseChinese) { "无法恢复原 DVD 介质：$($_.Exception.Message)" } else { "Could not restore the previous DVD media: $($_.Exception.Message)" }) }
            } elseif ($dvd -and -not $originalDvd) {
                try { Remove-VMDvdDrive -VMDvdDrive $dvd -Confirm:$false }
                catch { Write-Warning $(if ($script:UseChinese) { "无法卸载新 DVD 驱动器：$($_.Exception.Message)" } else { "Could not detach the new DVD drive: $($_.Exception.Message)" }) }
            }
            if ($newDisk) {
                try { Remove-VMHardDiskDrive -VMHardDiskDrive $newDisk -Confirm:$false }
                catch { Write-Warning $(if ($script:UseChinese) { "无法卸载新 VHDX：$($_.Exception.Message)" } else { "Could not detach the new VHDX: $($_.Exception.Message)" }) }
            }
        } else {
            Write-Warning $(Get-UiText 'VM identity or state could not be verified for rollback. Review its attachments before retrying.' '无法核实虚拟机身份或状态，未进行回退。请核对挂载配置后重试。')
        }
        if (Test-Path -LiteralPath $vhdPath) {
            Write-Warning $(if ($script:UseChinese) { "已保留 VHDX 文件 $vhdPath，请检查后再试。" } else { "The VHDX file was retained at '$vhdPath'. Inspect it before retrying." })
        }
        throw $failure
    }

    $cfg.IsoPath = $isoPath
    $cfg.GuestLanBlock = $false
    try { Save-Config }
    catch { throw $(if ($script:UseChinese) { "启动介质已就绪，但无法保存 ISO 路径和客户机防火墙状态。请先保存配置再启动虚拟机。详情：$($_.Exception.Message)" } else { "Boot media is ready, but the ISO path and guest firewall status could not be saved. Save the configuration before retrying Start VM: $($_.Exception.Message)" }) }

    try {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\vmconnect.exe') -ArgumentList "localhost `"$($vm.Name.Replace('"', '\"'))`""
    } catch {
        Write-Warning $(Get-UiText 'Open the existing VM console in Hyper-V Manager to interact with Windows Setup.' '请在 Hyper-V 管理器中连接现有虚拟机，再操作 Windows 安装程序。')
    }
    Write-Host $(Get-UiText 'If prompted in the VM console, press a key to boot from the installation DVD.' '如果虚拟机控制台提示从 DVD 启动，请按任意键。')
    try { Start-VM -VM $prepared.VM }
    catch { throw $(if ($script:UseChinese) { "启动介质已就绪。请解决启动错误后，通过主菜单启动虚拟机。详情：$($_.Exception.Message)" } else { "Boot media is ready. Use Start VM to retry after resolving the start error: $($_.Exception.Message)" }) }

    Write-Host $(Get-UiText 'VM started with the installation DVD first in the boot order. Continue Windows Setup in the VM console.' "虚拟机已启动，安装 DVD 为首选启动设备。请在虚拟机控制台继续安装 Windows。") -ForegroundColor Green
    Write-Host $(Get-UiText 'After installation, reapply any guest-side firewall profile needed by this VM.' '安装完成后，请按需重新应用客户机防火墙配置。')
}


function Edit-Resources {
    $cfg = Get-VMConfig
    $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
    if ($vm.State -ne 'Off') {
        throw $(Get-UiText 'Shut down the VM before changing CPU or memory settings.' '请在调整 CPU 或内存前关闭虚拟机。')
    }

    Write-Header $(Get-UiText 'Edit VM resources' '调整虚拟机资源')
    $cfg.VCPU = Read-Int $(Get-UiText 'vCPU count' '虚拟 CPU 数量') ([Math]::Max(2, [int]$cfg.VCPU)) 2 12
    $cfg.StartupGB = Read-Int $(Get-UiText 'Startup memory GB' '启动内存（GB）') ([int]$cfg.StartupGB) 4 16
    $cfg.MinimumGB = Read-Int $(Get-UiText 'Minimum memory GB' '最小内存（GB）') ([int]$cfg.MinimumGB) 4 16
    $cfg.MaximumGB = Read-Int $(Get-UiText 'Maximum memory GB' '最大内存（GB）') ([int]$cfg.MaximumGB) 4 24
    if ($cfg.MinimumGB -gt $cfg.StartupGB -or $cfg.StartupGB -gt $cfg.MaximumGB) {
        throw $(Get-UiText 'Memory values must satisfy Minimum <= Startup <= Maximum.' '内存配置必须满足最小内存 ≤ 启动内存 ≤ 最大内存。')
    }

    Set-VMProcessor -VMName $cfg.VMName -Count $cfg.VCPU
    Set-VMMemory -VMName $cfg.VMName -DynamicMemoryEnabled $true `
        -StartupBytes ([int64]$cfg.StartupGB * 1GB) `
        -MinimumBytes ([int64]$cfg.MinimumGB * 1GB) `
        -MaximumBytes ([int64]$cfg.MaximumGB * 1GB) -Buffer 20

    Save-Config
    Write-Host $(Get-UiText 'CPU and memory settings updated.' 'CPU 和内存配置已更新。') -ForegroundColor Green
}

# ------------------------------ Checkpoint manager ------------------------------

function Show-CheckpointMenu {
    $cfg = Get-VMConfig
    while ($true) {
        Write-Header $(if ($script:UseChinese) { "检查点管理 · $($cfg.VMName)" } else { "Checkpoint manager - $($cfg.VMName)" })
        $vm = Get-VM -Name $cfg.VMName -ErrorAction Stop
        $snaps = @(Get-VMSnapshot -VMName $cfg.VMName -ErrorAction SilentlyContinue)
        if ($snaps.Count -eq 0) {
            Write-Host $(Get-UiText 'No checkpoints found.' '未找到检查点。') -ForegroundColor Yellow
        } else {
            $snaps | Sort-Object CreationTime |
                Format-Table -Property (Get-UiDisplayField Name, SnapshotType, CreationTime) -AutoSize
        }
        Write-Host ''
        Write-Host $(Get-UiText '[1] Create Production checkpoint' '[1] 创建生产检查点')
        Write-Host $(Get-UiText '[2] Restore checkpoint (VM will be shut down)' '[2] 恢复检查点（会关闭虚拟机）')
        Write-Host $(Get-UiText '[3] Delete checkpoint' '[3] 删除检查点')
        Write-Host $(Get-UiText '[4] Export VM (backup copy; VM must be off)' '[4] 导出虚拟机备份（须先关机）')
        Write-Host $(Get-UiText '[0] Back' '[0] 返回')
        $choice = Read-Host $(Get-UiText 'Select' '请选择')
        try {
            switch ($choice) {
                '1' {
                    $name = Read-Text $(Get-UiText 'Checkpoint name' '检查点名称') ("Manual-" + (Get-Date -Format 'yyyyMMdd-HHmm'))
                    Checkpoint-VM -VMName $cfg.VMName -SnapshotName $name
                    Write-Host $(if ($script:UseChinese) { "已创建检查点：$name" } else { "Created: $name" }) -ForegroundColor Green
                    Pause-Menu
                }
                '2' {
                    if ($snaps.Count -eq 0) { throw $(Get-UiText 'No checkpoints available.' '没有可用的检查点。') }
                    for ($i=0; $i -lt $snaps.Count; $i++) {
                        Write-Host "[$($i+1)] $($snaps[$i].Name) - $($snaps[$i].CreationTime)"
                    }
                    $n = Read-Int $(Get-UiText 'Select checkpoint number' '选择检查点编号') 1 1 $snaps.Count
                    $target = $snaps[$n-1]
                    if ($vm.State -ne 'Off') {
                        if (Read-YesNo $(Get-UiText 'VM is running. Shut it down now?' '虚拟机正在运行，现在关机吗？') $true) {
                            Stop-VM -Name $cfg.VMName
                            $limit = (Get-Date).AddMinutes(3)
                            do {
                                Start-Sleep -Seconds 2
                                $vm = Get-VM -Name $cfg.VMName
                            } while ($vm.State -ne 'Off' -and (Get-Date) -lt $limit)
                            if ($vm.State -ne 'Off') { throw $(Get-UiText 'VM did not shut down. Shut it down manually.' '虚拟机未能关机，请手动关闭后重试。') }
                        } else { throw $(Get-UiText 'Restore cancelled.' '已取消恢复检查点。') }
                    }
                    Restore-VMSnapshot -VMSnapshot $target -Confirm:$false
                    Write-Host $(if ($script:UseChinese) { "已恢复检查点：$($target.Name)" } else { "Restored: $($target.Name)" }) -ForegroundColor Green
                    Pause-Menu
                }
                '3' {
                    if ($snaps.Count -eq 0) { throw $(Get-UiText 'No checkpoints available.' '没有可用的检查点。') }
                    for ($i=0; $i -lt $snaps.Count; $i++) {
                        Write-Host "[$($i+1)] $($snaps[$i].Name)"
                    }
                    $n = Read-Int $(Get-UiText 'Select checkpoint number to delete' '选择要删除的检查点编号') 1 1 $snaps.Count
                    $target = $snaps[$n-1]
                    if (Read-YesNo $(if ($script:UseChinese) { "永久删除检查点 $($target.Name) 吗？" } else { "Permanently delete checkpoint '$($target.Name)'?" }) $false) {
                        Remove-VMSnapshot -VMSnapshot $target -Confirm:$false
                    }
                    Pause-Menu
                }
                '4' {
                    if ($vm.State -ne 'Off') { throw $(Get-UiText 'Shut down the VM before export.' '请关闭虚拟机后再导出。') }
                    $dest = Show-FolderDialog -Description $(Get-UiText 'Choose VM export backup folder' '选择虚拟机备份的导出文件夹') -SelectedPath $cfg.Root
                    if (-not $dest) { $dest = Read-Text $(Get-UiText 'Export folder path' '导出文件夹路径') $cfg.Root }
                    New-Item -ItemType Directory -Path $dest -Force | Out-Null
                    Export-VM -Name $cfg.VMName -Path $dest
                    Write-Host $(if ($script:UseChinese) { "虚拟机已导出到 $dest。" } else { "VM exported to $dest" }) -ForegroundColor Green
                    Pause-Menu
                }
                '0' { return }
                default { Write-Warning $(Get-UiText 'Invalid choice.' '选项无效。'); Pause-Menu }
            }
        } catch {
            Write-Host $(if ($script:UseChinese) { "检查点操作失败：$($_.Exception.Message)" } else { "Checkpoint operation failed: $($_.Exception.Message)" }) -ForegroundColor Red
            Pause-Menu
        }
    }
}

# ------------------------------ Main menu ------------------------------

function Get-VMConnectDisplayLimits {
    [pscustomobject]@{ MinWidth = 800; MinHeight = 600; MaxWidth = 4096; MaxHeight = 2560 }
}

function ConvertTo-VMConnectResolution {
    param([string]$Text)

    $limits = Get-VMConnectDisplayLimits
    $bounds = "$($limits.MinWidth) × $($limits.MinHeight) – $($limits.MaxWidth) × $($limits.MaxHeight)"
    if ($Text -notmatch '^\s*([0-9]{3,4})\s*[xX×]\s*([0-9]{3,4})\s*$') {
        throw (Get-UiText "Enter width x height, for example 1600x1000. Allowed range: $bounds." "请输入宽度 × 高度，例如 1600x1000。允许范围：$bounds。")
    }
    $width = [int]$Matches[1]
    $height = [int]$Matches[2]
    if ($width -lt $limits.MinWidth -or $height -lt $limits.MinHeight -or
        $width -gt $limits.MaxWidth -or $height -gt $limits.MaxHeight) {
        throw (Get-UiText "Resolution is outside the allowed range: $bounds." "分辨率超出允许范围：$bounds。")
    }
    [pscustomobject]@{ Width = $width; Height = $height }
}

function Select-VMConnectResolution {
    $groups = @(
        @{ Ratio = '3:2'; Values = @('1440x960','1920x1280','2160x1440','3000x2000','3840x2560') }
        @{ Ratio = '16:9'; Values = @('1280x720','1920x1080','2560x1440','3200x1800','3840x2160') }
        @{ Ratio = '16:10'; Values = @('1280x800','1920x1200','2560x1600','3200x2000','3840x2400') }
    )
    $presets = @($groups | ForEach-Object { $_.Values })
    $number = 0
    foreach ($group in $groups) {
        Write-Host ''
        Write-Host $group.Ratio -ForegroundColor Cyan
        foreach ($resolution in $group.Values) {
            $number++
            Write-Host "  [$number] $($resolution.Replace('x',' × '))"
        }
    }

    $manual = $presets.Count + 1
    Write-Host "  [$manual] $(Get-UiText 'Enter a custom resolution' '手动输入自定义分辨率')"
    Write-Host "  [0] $(Get-UiText 'Back' '返回')"
    $choice = Read-Int (Get-UiText 'Choose a resolution' '选择分辨率') 0 0 $manual
    if ($choice -eq 0) { return }
    if ($choice -lt $manual) { return (ConvertTo-VMConnectResolution $presets[$choice - 1]) }

    while ($true) {
        $entry = Read-Host (Get-UiText 'Enter width x height, e.g. 1600x1000 (Enter cancels)' '输入宽度 × 高度，例如 1600x1000（回车取消）')
        if ([string]::IsNullOrWhiteSpace($entry)) { return }
        try { return (ConvertTo-VMConnectResolution $entry) }
        catch { Write-Warning $_.Exception.Message }
    }
}

function Get-VMConnectMonitorGeometry {
    if (-not ('IsolationManager.DisplayMonitor' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace IsolationManager
{
    public static class DisplayMonitor
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct Point { public int X, Y; }

        [StructLayout(LayoutKind.Sequential)]
        private struct Rect
        {
            public int Left, Top, Right, Bottom;
            public int Width { get { return Right - Left; } }
            public int Height { get { return Bottom - Top; } }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MonitorInfo
        {
            public int Size;
            public Rect Display, Work;
            public int Flags;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool GetCursorPos(out Point point);

        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(Point point, uint flags);

        [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW", SetLastError = true)]
        private static extern bool GetMonitorInfo(IntPtr handle, ref MonitorInfo info);

        [DllImport("shcore.dll")]
        private static extern int GetScaleFactorForMonitor(IntPtr monitor, out int percent);

        [DllImport("user32.dll")]
        private static extern uint GetDpiForSystem();

        public static int[] ReadPhysicalGeometry()
        {
            // PER_MONITOR_AWARE_V2 prevents DPI virtualization of screen coordinates.
            IntPtr previous = SetThreadDpiAwarenessContext(new IntPtr(-4));
            if (previous == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try
            {
                Point cursor;
                bool hasCursor = GetCursorPos(out cursor);
                if (!hasCursor) cursor = new Point();

                IntPtr monitor = MonitorFromPoint(cursor, 2); // MONITOR_DEFAULTTONEAREST
                var info = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
                if (!GetMonitorInfo(monitor, ref info)) throw new Win32Exception(Marshal.GetLastWin32Error());
                int scalePercent;
                if (GetScaleFactorForMonitor(monitor, out scalePercent) != 0 || scalePercent <= 0)
                    scalePercent = (int)Math.Round(GetDpiForSystem() * 100.0 / 96);
                return new[] { info.Display.Width, info.Display.Height, info.Work.Width, info.Work.Height, hasCursor ? 1 : 0, scalePercent };
            }
            finally { SetThreadDpiAwarenessContext(previous); }
        }
    }
}
'@
    }
    $size = [IsolationManager.DisplayMonitor]::ReadPhysicalGeometry()
    [pscustomobject]@{
        Width = $size[0]; Height = $size[1]; WorkWidth = $size[2]; WorkHeight = $size[3]
        CursorMonitor = [bool]$size[4]; ScalePercent = $size[5]
    }
}

function Get-VMConnectNearFullscreenResolution {
    $monitor = Get-VMConnectMonitorGeometry
    $limits = Get-VMConnectDisplayLimits
    # Use calibrated 96-DPI window margins after Windows has excluded the taskbar.
    $scale = $monitor.ScalePercent / 100.0
    $workWidth = [Math]::Max(1.0, $monitor.WorkWidth - 12 * $scale)
    $workHeight = [Math]::Max(1.0, $monitor.WorkHeight - 106 * $scale)
    $fit = [Math]::Min(1.0, [Math]::Min($limits.MaxWidth / $workWidth, $limits.MaxHeight / $workHeight))
    $width = [int](2 * [Math]::Round($workWidth * $fit / 2))
    $height = [int](2 * [Math]::Round($workHeight * $fit / 2))
    if ($width -lt $limits.MinWidth -or $height -lt $limits.MinHeight) {
        throw (Get-UiText 'This monitor work area is too small for near fullscreen.' '此屏幕的工作区太小，无法计算近全屏分辨率。')
    }
    if (-not $monitor.CursorMonitor) {
        Write-Host (Get-UiText 'Pointer position unavailable. Using the primary monitor.' '无法读取鼠标位置，改用主屏幕。')
    }
    Write-Host (Get-UiText "Monitor: $($monitor.Width) × $($monitor.Height), scaling $($monitor.ScalePercent)%. Work area: $($monitor.WorkWidth) × $($monitor.WorkHeight)." "屏幕：$($monitor.Width) × $($monitor.Height)，缩放 $($monitor.ScalePercent)%。扣除任务栏等保留区域后的工作区：$($monitor.WorkWidth) × $($monitor.WorkHeight)。")
    ConvertTo-VMConnectResolution ('{0}x{1}' -f $width, $height)
}

function Get-VMConnectDisplayConfig {
    param([string]$Path, [string]$VMName)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $command = 'vmconnect.exe localhost "{0}" /edit' -f $VMName
        throw (Get-UiText "No saved enhanced-session settings. Run $command and save the connection settings first." "尚未找到增强会话配置。请先运行 $command 并保存连接设置。")
    }
    $hash = (Get-FileHash -LiteralPath $Path).Hash
    $xml = [System.Xml.XmlDocument]::new()
    $xml.PreserveWhitespace = $true
    $xml.XmlResolver = $null
    $readerSettings = [System.Xml.XmlReaderSettings]::new()
    $readerSettings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $readerSettings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($Path, $readerSettings)
    try { $xml.Load($reader) } finally { $reader.Dispose() }

    $values = @{}
    foreach ($name in 'DesktopSize','FullScreen','UseAllMonitors','SavedConfigExists') {
        $nodes = $xml.SelectNodes("/configuration/Microsoft.Virtualization.Client.RdpOptions/setting[@name='$name']/value")
        if ($nodes.Count -ne 1) {
            throw (Get-UiText "Unexpected VMConnect configuration structure for $name." "VMConnect 配置中的 $name 字段结构异常。")
        }
        $values[$name] = $nodes[0]
    }
    [pscustomobject]@{ Xml = $xml; Hash = $hash; Values = $values }
}

function Set-VMConnectDisplayResolution {
    param([string]$Path, [string]$VMName, [int]$Width, [int]$Height)

    $resolution = ConvertTo-VMConnectResolution ('{0}x{1}' -f $Width, $Height)
    $session = (Get-Process -Id $PID).SessionId
    $config = Get-VMConnectDisplayConfig -Path $Path -VMName $VMName
    $settings = @{
        DesktopSize = "$($resolution.Width), $($resolution.Height)"
        FullScreen = 'False'
        UseAllMonitors = 'False'
        SavedConfigExists = 'True'
    }
    $changed = $false
    foreach ($key in $settings.Keys) {
        if ($config.Values[$key].InnerText -ne $settings[$key]) {
            $config.Values[$key].InnerText = $settings[$key]
            $changed = $true
        }
    }

    if ($changed) {
        $suffix = [guid]::NewGuid().ToString('N')
        $temporary = "$Path.$suffix.tmp"
        $backup = "$Path.$suffix.bak"
        try {
            $config.Xml.Save($temporary)
            if (Get-Process -Name vmconnect -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $session) {
                throw (Get-UiText 'Close all VMConnect windows in this Windows session, then try again.' '请先关闭此 Windows 会话中的所有 VMConnect 窗口，再重试。')
            }
            if ((Get-FileHash -LiteralPath $Path).Hash -ne $config.Hash) {
                throw (Get-UiText 'VMConnect settings changed while editing. Try again.' 'VMConnect 配置在编辑期间发生变化，请重试。')
            }
            [IO.File]::Replace($temporary, $Path, $backup)
        } finally {
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -ErrorAction SilentlyContinue }
        }
        Write-Host (Get-UiText "Previous configuration backed up to $backup" "原配置已备份到 $backup")
    }

    Write-Host (Get-UiText "Saved windowed resolution: $Width × $Height. Reconnect using Enhanced Session." "已保存窗口分辨率：$Width × $Height。请重新连接增强会话。") -ForegroundColor Green
}

function Show-VMConnectDisplayMenu {
    $cfg = Get-VMConfig
    $matchedVMs = @(Get-VM -Name $cfg.VMName | Where-Object Name -EQ $cfg.VMName)
    if ($matchedVMs.Count -ne 1) {
        throw (Get-UiText "Cannot uniquely identify VM '$($cfg.VMName)'." "无法唯一识别虚拟机 $($cfg.VMName)。")
    }
    $vm = $matchedVMs[0]
    $path = Join-Path $env:APPDATA "Microsoft\Windows\Hyper-V\Client\1.0\vmconnect.rdp.$($vm.Id).config"
    $defaultWidth = 1280
    $defaultHeight = 720
    while ($true) {
        Write-Header (Get-UiText 'VMConnect Display Manager' 'VMConnect 显示管理')
        Write-Host (Get-UiText "Virtual machine: $($vm.Name)" "虚拟机：$($vm.Name)")
        Write-Host (Get-UiText '[1] Standard Window (1280 × 720)' '[1] 标准窗口（1280 × 720）')
        Write-Host (Get-UiText '[2] Near Fullscreen (current monitor, excluding the taskbar)' '[2] 近全屏（按当前屏幕计算，扣除任务栏）')
        Write-Host (Get-UiText '[3] Custom Resolution' '[3] 自定义分辨率')
        Write-Host (Get-UiText '[4] Restore Default Resolution (1280 × 720)' '[4] 恢复默认分辨率（1280 × 720）')
        Write-Host (Get-UiText '[5] Show Current Resolution' '[5] 显示当前保存的分辨率')
        Write-Host (Get-UiText '[0] Back' '[0] 返回')
        Write-Host ''
        Write-Host (Get-UiText 'Enhanced Session renders at the selected pixel size and may follow host DPI scaling. Use 100% guest display scaling if supported and desired.' '增强会话按设定的像素尺寸原生渲染，DPI 缩放可能跟随宿主机。如需减小界面元素，并且客户机允许，请在客户机的「设置 → 系统 → 显示 → 缩放」中选择 100%。')

        $choice = Read-Host (Get-UiText 'Select' '请选择')
        try {
            switch ($choice) {
                { $_ -in '1','4' } {
                    Set-VMConnectDisplayResolution -Path $path -VMName $vm.Name -Width $defaultWidth -Height $defaultHeight
                }
                '2' {
                    [void](Read-Host (Get-UiText 'Move the pointer to the monitor you want, then press Enter' '将鼠标移到目标宿主屏幕，然后按 Enter'))
                    $resolution = Get-VMConnectNearFullscreenResolution
                    Set-VMConnectDisplayResolution -Path $path -VMName $vm.Name -Width $resolution.Width -Height $resolution.Height
                }
                '3' {
                    $resolution = Select-VMConnectResolution
                    if ($resolution) {
                        Set-VMConnectDisplayResolution -Path $path -VMName $vm.Name -Width $resolution.Width -Height $resolution.Height
                    }
                }
                '5' {
                    $display = Get-VMConnectDisplayConfig -Path $path -VMName $vm.Name
                    $values = $display.Values
                    Write-Host (Get-UiText "Saved desktop size (width, height): $($values.DesktopSize.InnerText)" "保存的桌面尺寸（宽度、高度）：$($values.DesktopSize.InnerText)")
                    Write-Host (Get-UiText "Full screen: $($values.FullScreen.InnerText). All monitors: $($values.UseAllMonitors.InnerText)." "全屏：$(Get-UiDisplayValue $values.FullScreen.InnerText)。多屏：$(Get-UiDisplayValue $values.UseAllMonitors.InnerText)。")
                    Write-Host (Get-UiText "Saved preset active: $($values.SavedConfigExists.InnerText)." "已启用已保存的配置：$(Get-UiDisplayValue $values.SavedConfigExists.InnerText)。")
                    Write-Host $path
                }
                '0' { return }
                default { Write-Warning (Get-UiText 'Invalid choice.' '选项无效。') }
            }
        } catch {
            Write-Host (Get-UiText "Display operation failed: $($_.Exception.Message)" "显示设置操作失败：$($_.Exception.Message)") -ForegroundColor Red
        }
        Pause-Menu
    }
}


function Show-VMStatus {
    $cfg = Get-VMConfig
    $vm = Get-VM -Name $cfg.VMName -ErrorAction SilentlyContinue
    if (-not $vm) {
        Write-Host $(Get-UiText 'VM has not been created.' '尚未创建虚拟机。') -ForegroundColor Yellow
        return
    }
    $vm | Format-List -Property (Get-UiDisplayField Name, State, Generation, CPUUsage, MemoryAssigned, Uptime)
    Get-VMMemory -VMName $cfg.VMName |
        Format-List -Property (@(Get-UiDisplayField DynamicMemoryEnabled, Startup, Minimum, Buffer) + @{Label=$(Get-UiText 'Maximum memory (bytes)' '最大内存（字节）');Expression={$_.Maximum}})
    Get-VMProcessor -VMName $cfg.VMName |
        Format-List -Property (@(Get-UiDisplayField Count, Reserve, RelativeWeight) + @{Label=$(Get-UiText 'CPU limit (%)' 'CPU 上限（%）');Expression={$_.Maximum}})
    Get-VMNetworkAdapter -VMName $cfg.VMName |
        Format-Table -Property (Get-UiDisplayField Name, SwitchName, Status, MacAddress) -AutoSize
}

function Initialize-Manager {
    Load-Config
    if ($null -eq $script:Config) {
        $script:Config = New-DefaultConfig
        Write-Header $(Get-UiText 'First-time setup' '首次设置')
        Write-Host $(Get-UiText 'Choose the workspace folder and Windows ISO. You can change these later.' '请先选择工作区文件夹和 Windows 安装 ISO，之后可在主菜单修改。')
        Select-RootFolder -DeferSave
        Select-IsoFile -DeferSave
        $cfg = Get-VMConfig
        $cfg.VMName = Read-Text $(Get-UiText 'VM name' '虚拟机名称') $cfg.VMName
        $cfg.VMSwitchName = Read-Text $(Get-UiText 'Internal switch name' '内部虚拟交换机名称') $cfg.VMSwitchName
        $cfg.NatName = Read-Text $(Get-UiText 'NAT name' 'NAT 名称') $cfg.NatName
        $cfg.VCPU = Read-Int $(Get-UiText 'vCPU count' '虚拟 CPU 数量') ([Math]::Max(2, [int]$cfg.VCPU)) 2 12
        $cfg.StartupGB = Read-Int $(Get-UiText 'Startup memory GB' '启动内存（GB）') ([int]$cfg.StartupGB) 4 16
        $cfg.MinimumGB = Read-Int $(Get-UiText 'Minimum memory GB' '最小内存（GB）') ([int]$cfg.MinimumGB) 4 16
        $cfg.MaximumGB = Read-Int $(Get-UiText 'Maximum memory GB' '最大内存（GB）') ([int]$cfg.MaximumGB) 4 24
        $cfg.DiskGB = Read-Int $(Get-UiText 'Dynamic VHDX maximum size GB' '动态扩展 VHDX 的最大容量（GB）') ([int]$cfg.DiskGB) 64 2048
        if ($cfg.MinimumGB -gt $cfg.StartupGB -or $cfg.StartupGB -gt $cfg.MaximumGB) {
            throw $(Get-UiText 'Memory values must satisfy Minimum <= Startup <= Maximum.' '内存配置必须满足最小内存 ≤ 启动内存 ≤ 最大内存。')
        }
        Save-Config
    }
}

try {
    Require-HyperV
    Initialize-Manager

    while ($true) {
        $cfg = Get-VMConfig
        Write-Header $(Get-UiText 'Hyper-V Isolation Manager' 'Hyper-V 隔离管理器')
        Write-Host $(if ($script:UseChinese) { "虚拟机：$($cfg.VMName)" } else { "VM:       $($cfg.VMName)" })
        Write-Host $(if ($script:UseChinese) { "工作区：$($cfg.Root)" } else { "Workspace:$($cfg.Root)" })
        Write-Host $(if ($script:UseChinese) { "安装 ISO：$($cfg.IsoPath)" } else { "ISO:      $($cfg.IsoPath)" })
        Write-Host $(if ($script:UseChinese) { "网络：$(Get-UiDisplayValue $cfg.NetworkMode)" } else { "Network:  $($cfg.NetworkMode)" })
        Write-Host $(if ($script:UseChinese) { "虚拟 CPU：$($cfg.VCPU)" } else { "CPU:      $($cfg.VCPU) vCPU" })
        Write-Host $(if ($script:UseChinese) { "动态内存：$($cfg.MinimumGB)–$($cfg.MaximumGB) GB（启动内存 $($cfg.StartupGB) GB）" } else { "Memory:   $($cfg.MinimumGB)-$($cfg.MaximumGB) GB dynamic (startup $($cfg.StartupGB) GB)" })
        Write-Host ''
        Show-VMStatus
        Write-Host ''
        Write-Host $(Get-UiText '[1] Create VM (first-time deployment)' '[1] 首次部署并创建虚拟机')
        Write-Host $(Get-UiText '[2] Reinstall existing VM OS' '[2] 重装现有虚拟机的操作系统')
        Write-Host $(Get-UiText '[3] Start VM' '[3] 启动虚拟机')
        Write-Host $(Get-UiText '[4] Graceful shutdown VM' '[4] 正常关闭虚拟机')
        Write-Host $(Get-UiText '[5] Network mode menu' '[5] 网络模式')
        Write-Host $(Get-UiText '[6] Firewall menu' '[6] 防火墙与 ACL')
        Write-Host $(Get-UiText '[7] Checkpoint manager' '[7] 检查点管理')
        Write-Host $(Get-UiText '[8] Modify CPU / memory' '[8] 调整 CPU 和内存')
        Write-Host $(Get-UiText '[9] Change workspace folder / ISO path' '[9] 更改工作区文件夹或 ISO 路径')
        Write-Host (Get-UiText '[D] VMConnect Display Manager' '[D] VMConnect 显示管理')
        Write-Host $(Get-UiText '[E] Open workspace in Explorer' '[E] 在资源管理器中打开工作区')
        Write-Host $(Get-UiText '[S] Save current configuration' '[S] 保存当前配置')
        Write-Host $(Get-UiText '[0] Exit' '[0] 退出')
        $choice = Read-Host $(Get-UiText 'Select' '请选择')
        try {
            switch ($choice.ToUpperInvariant()) {
                '1' {
                    New-IsolationVM
                    Pause-Menu
                }
                '2' {
                    Invoke-ExistingVMReinstall
                    Pause-Menu
                }
                '3' {
                    Start-VM -Name $cfg.VMName
                    Pause-Menu
                }
                '4' {
                    Stop-VM -Name $cfg.VMName
                    Pause-Menu
                }
                '5' { Show-NetworkMenu }
                '6' { Show-FirewallMenu }
                '7' { Show-CheckpointMenu }
                '8' {
                    Edit-Resources
                    Pause-Menu
                }
                '9' {
                    $existingVm = Get-VM -Name $cfg.VMName -ErrorAction SilentlyContinue
                    if ($existingVm) {
                        Write-Host $(Get-UiText 'VM already exists: its storage location is fixed. Only the installation ISO reference can be changed.' '虚拟机已存在，本选项仅更新安装 ISO 路径。虚拟机的存储位置固定。') -ForegroundColor Yellow
                        Select-IsoFile
                    } else {
                        Select-RootFolder
                        Select-IsoFile
                    }
                    Pause-Menu
                }
                'D' { Show-VMConnectDisplayMenu }
                'E' {
                    if (Test-Path $cfg.Root) {
                        Start-Process explorer.exe -ArgumentList "`"$($cfg.Root)`""
                    } else {
                        Write-Warning $(Get-UiText 'Workspace folder does not exist yet.' '工作区文件夹尚不存在。')
                    }
                    Pause-Menu
                }
                'S' {
                    Save-Config
                    Write-Host $(Get-UiText 'Configuration saved.' '配置已保存。') -ForegroundColor Green
                    Pause-Menu
                }
                '0' { return }
                default {
                    Write-Warning $(Get-UiText 'Invalid choice.' '选项无效。')
                    Pause-Menu
                }
            }
        } catch {
            Write-Host ''
            Write-Host $(if ($script:UseChinese) { "操作失败：$($_.Exception.Message)" } else { "Operation failed: $($_.Exception.Message)" }) -ForegroundColor Red
            Write-Host $(Get-UiText 'No unrelated NAT or virtual switch was automatically removed.' '管理器仅处理当前配置所对应的 NAT 和虚拟交换机。')
            Pause-Menu
        }
    }
}
catch {
    Write-Host $(if ($script:UseChinese) { "管理器无法启动：$($_.Exception.Message)" } else { "FATAL: $($_.Exception.Message)" }) -ForegroundColor Red
    Write-Host $(Get-UiText 'Run in an elevated PowerShell session with Hyper-V installed.' '请安装 Hyper-V，并通过管理员 PowerShell 运行此脚本。')
    exit 1
}
