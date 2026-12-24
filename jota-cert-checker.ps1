<#
.SYNOPSIS
    Checks the SSL/TLS certificate expiration date of a list of sites.

.DESCRIPTION
    PowerShell port of jota-cert-checker.sh by Julio Sanz (www.elarraydejota.com)
    Original project: https://github.com/juliojsb/jota-cert-checker
    License: GPLv3, same as the original.

    Works on Windows PowerShell 5.1 and PowerShell 7+. OpenSSL is not needed.

    Certificates are deliberately NOT validated: the script only reads the expiration
    date, so expired and self-signed certificates can be reported too.

.PARAMETER SiteList
    File with one site per line, as host:port. The port defaults to 443. Blank lines and
    lines starting with # are ignored. (-f)

.PARAMETER Output
    terminal (default) or html. (-o)

.PARAMETER MailTo
    Address(es) to send the HTML report to. Only with -o html. (-m)

.PARAMETER SlackChannel
    ID of the Slack channel (such as C0123456789) to send the report to. Only with
    -o html. The token is read from the slack_token environment variable. (-s)

.EXAMPLE
    .\jota-cert-checker.ps1 -f sitelist -o terminal

.EXAMPLE
    .\jota-cert-checker.ps1 -f sitelist -o html

.EXAMPLE
    .\jota-cert-checker.ps1 -f sitelist -o html -m mail@example.com -SmtpServer smtp.example.com -MailFrom certs@example.com

.EXAMPLE
    .\jota-cert-checker.ps1 -f sitelist -o html -s C0123456789
#>
[CmdletBinding()]
param(
    [Alias('f')][string]$SiteList,
    [Alias('o')][ValidateSet('terminal', 'html')][string]$Output = 'terminal',
    [Alias('m')][string[]]$MailTo,
    [Alias('s')][string]$SlackChannel,
    [Alias('h')][switch]$Help,

    # As in the original, these can also be set with environment variables
    [int]$WarningDays = $(if ($env:warning_days) { $env:warning_days } else { 300 }),
    [int]$AlertDays = $(if ($env:alert_days) { $env:alert_days } else { 150 }),
    [string]$HtmlFile = $(if ($env:html_file) { $env:html_file } else { 'certs_check.html' }),
    [string]$ImgFile = $(if ($env:img_file) { $env:img_file } else { 'certs_check.png' }),
    [string]$SlackToken = $env:slack_token,
    [ValidateRange(1, 300)][int]$TimeoutSeconds = 5,
    [switch]$ShowPort,

    # Mail server (the original relied on the local mutt configuration)
    [string]$SmtpServer = 'localhost',
    [int]$SmtpPort = 25,
    [string]$MailFrom = 'jota-cert-checker@example.com',
    [switch]$SmtpUseSsl,
    [pscredential]$SmtpCredential
)

$ErrorActionPreference = 'Stop'

#
# VARIABLES
#

$esc = [char]27
$styles = @{
    Ok      = @{ Ansi = "$esc[38;5;40m"; Html = '#33FF4F' }
    Warning = @{ Ansi = "$esc[38;5;220m"; Html = '#FFE032' }
    Alert   = @{ Ansi = "$esc[38;5;208m"; Html = '#FF8F32' }
    Expired = @{ Ansi = "$esc[38;5;196m"; Html = '#EF3434' }
    Unknown = @{ Ansi = "$esc[38;5;246m"; Html = '#999493' }
}
$legend = [ordered]@{
    Ok      = "More than $WarningDays days left until the certificate expires"
    Warning = "The certificate will expire in $WarningDays days or less"
    Alert   = "The certificate will expire in $AlertDays days or less"
    Expired = 'The certificate has already expired'
    Unknown = 'The site could not be reached or returned no certificate'
}

#
# FUNCTIONS
#

function Show-Usage {
    @'

You must always specify the -f option with the name of the file that contains the list of sites to check
Options:
    -f [ sitelist file ]          list of sites (host:port) to check
    -o [ html | terminal ]        output (default: terminal)
    -m [ mail ]                   mail address to send the report to (html only)
    -s [ slack_channel_id ]       slack channel ID to send the report to (html only)
    -h                            help

    -WarningDays / -AlertDays     thresholds in days (default: 300 / 150)
    -ShowPort                     show host:port instead of host
    -TimeoutSeconds               connection timeout (default: 5)
    -HtmlFile / -ImgFile          report file names
    -SmtpServer, -SmtpPort, -SmtpUseSsl, -SmtpCredential, -MailFrom

Examples:

    # Terminal mode
    .\jota-cert-checker.ps1 -f sitelist -o terminal

    # HTML mode
    .\jota-cert-checker.ps1 -f sitelist -o html

    # HTML mode, sending the results by email
    .\jota-cert-checker.ps1 -f sitelist -o html -m mail@example.com -SmtpServer smtp.example.com

    # HTML mode, sending the results to Slack
    $env:slack_token = 'your_slack_token'
    .\jota-cert-checker.ps1 -f sitelist -o html -s C0123456789

'@
}

# Relative output paths are placed next to the script, as in the original
function Resolve-OutputPath([string]$Path) {
    if ([IO.Path]::IsPathRooted($Path)) { return $Path }
    Join-Path $PSScriptRoot $Path
}

# Returns the expiration date in UTC; throws if there is no connection or no certificate
function Get-CertificateExpiration([string]$HostName, [int]$Port) {
    $timeoutMs = $TimeoutSeconds * 1000
    $script:remoteExpiration = $null
    $client = New-Object System.Net.Sockets.TcpClient
    $ssl = $null
    try {
        if (-not $client.ConnectAsync($HostName, $Port).Wait($timeoutMs)) {
            throw 'connection timed out'
        }
        $client.ReceiveTimeout = $timeoutMs
        $client.SendTimeout = $timeoutMs

        # Keep the date and accept any certificate: nothing is sent over this connection
        $callback = [System.Net.Security.RemoteCertificateValidationCallback] {
            param($s, $certificate, $chain, $errors)
            if ($certificate) {
                $x509 = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $certificate
                $script:remoteExpiration = $x509.NotAfter.ToUniversalTime()
            }
            $true
        }
        # Called when the server asks for a client certificate: we have none to offer, but
        # the server certificate is already available here, before the handshake fails
        $clientCallback = [System.Net.Security.LocalCertificateSelectionCallback] {
            param($s, $target, $localCertificates, $certificate, $issuers)
            if ($certificate) {
                $x509 = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $certificate
                $script:remoteExpiration = $x509.NotAfter.ToUniversalTime()
            }
            $null
        }
        $ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false, $callback, $clientCallback)

        # PowerShell 7 lets the system choose; 5.1 needs TLS 1.2 requested explicitly
        $protocols = [System.Security.Authentication.SslProtocols]'None'
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            $protocols = [System.Security.Authentication.SslProtocols]'Tls, Tls11, Tls12'
        }
        try {
            $ssl.AuthenticateAsClient($HostName, $null, $protocols, $false)
        }
        catch {
            # Not an error if the certificate arrived before the handshake failed
            if (-not $script:remoteExpiration) { throw }
        }
        if (-not $script:remoteExpiration) { throw 'no certificate received' }
        $script:remoteExpiration
    }
    finally {
        if ($ssl) { $ssl.Dispose() }
        $client.Dispose()
    }
}

function Test-Site([string]$Site) {
    $hostName, $port = $Site, '443'
    if ($Site -match '^(.+):(\d+)$') { $hostName, $port = $Matches[1], $Matches[2] }

    $result = [pscustomobject]@{
        Site       = $(if ($ShowPort) { "${hostName}:$port" } else { $hostName })
        Expiration = 'n/a'
        DaysLeft   = 'n/a'
        Status     = 'Unknown'
    }
    try {
        $expires = Get-CertificateExpiration $hostName $port
    }
    catch {
        Write-Verbose "${hostName}:$port - $($_.Exception.GetBaseException().Message)"
        return $result
    }

    $days = [int][math]::Truncate(($expires - $now).TotalDays)
    # Same format as openssl: "Nov  9 00:15:51 2022 GMT"
    $en = [Globalization.CultureInfo]::InvariantCulture
    $result.Expiration = '{0} {1,2} {2} GMT' -f $expires.ToString('MMM', $en), $expires.Day,
        $expires.ToString('HH:mm:ss yyyy', $en)
    $result.DaysLeft = $days
    $result.Status = if ($days -le 0) { 'Expired' }
        elseif ($days -le $AlertDays) { 'Alert' }
        elseif ($days -le $WarningDays) { 'Warning' }
        else { 'Ok' }
    $result
}

function Write-TerminalReport([string[]]$Sites) {
    # No color codes when the output is redirected to a file
    $useColor = -not [Console]::IsOutputRedirected
    $format = '| {0,-25} | {1,-25} | {2,-10} | {3,-8}'
    $paint = {
        param($Status, $Text)
        if ($useColor) { "$($styles[$Status].Ansi)$Text$esc[0m" } else { $Text }
    }

    ''
    $format -f 'SITE', 'EXPIRATION DAY', 'DAYS LEFT', 'STATUS'
    foreach ($site in $Sites) {
        $r = Test-Site $site
        & $paint $r.Status ($format -f $r.Site, $r.Expiration, $r.DaysLeft, $r.Status)
    }
    ''
    ' STATUS LEGEND'
    foreach ($status in $legend.Keys) {
        ' {0} - {1}' -f (& $paint $status $status.PadRight(8)), $legend[$status]
    }
    ''
}

function New-HtmlReport([string[]]$Sites) {
    $font = "font-family: 'Helvetica Neue', sans-serif;"
    $row = "<tr style=`"padding: 8px;text-align: left;$font`">"
    $table = '<table style="background-color: #C5E1E7;padding: 10px;box-shadow: 5px 10px 18px #888888;margin: 0 auto 20px auto;border: 1px solid black;">'
    $newRow = {
        param($Status, $Values)
        $cells = foreach ($value in $Values) {
            '<td style="padding: 8px;background-color: {0};">{1}</td>' -f $styles[$Status].Html,
                [Net.WebUtility]::HtmlEncode([string]$value)
        }
        "$row$(-join $cells)</tr>"
    }

    $headers = foreach ($name in 'Site', 'Expiration date', 'Days left', 'Status') {
        "<th style=`"padding: 8px;text-align: left;${font}font-weight: bold;`">$name</th>"
    }
    $siteRows = foreach ($site in $Sites) {
        $r = Test-Site $site
        & $newRow $r.Status @($r.Site, $r.Expiration, $r.DaysLeft, $r.Status)
    }
    $legendRows = foreach ($status in $legend.Keys) {
        & $newRow $status @($status, $legend[$status])
    }

    @"
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>SSL Certs expiration</title>
</head>
<body style="background-color: lightblue;">
<h1 style="color: navy;text-align: center;${font}font-size: 20px;font-weight: bold;">SSL Certs expiration checker</h1>
<a href="https://github.com/juliojsb/jota-cert-checker" style="position: absolute; top: 0; right: 0px"><img loading="lazy" width="100" height="100" src="https://github.blog/wp-content/uploads/2008/12/forkme_right_darkblue_121621.png?resize=100%2C100" alt="Fork me on GitHub"></a>
$table
$row$(-join $headers)</tr>
$($siteRows -join "`n")
</table>
$table
$($legendRows -join "`n")
</table>
</body>
</html>
"@
}

function Send-MailReport([string]$Html) {
    $message = New-Object System.Net.Mail.MailMessage
    $smtp = New-Object System.Net.Mail.SmtpClient($SmtpServer, $SmtpPort)
    try {
        $message.From = $MailFrom
        foreach ($address in $MailTo) { $message.To.Add($address) }
        $message.Subject = 'SSL certs expiration check'
        $message.IsBodyHtml = $true
        # Leave the "Fork me" ribbon out of the mail, as in the original
        $message.Body = ($Html -split "`r?`n" | Where-Object { $_ -notmatch 'forkme' }) -join "`r`n"
        $smtp.EnableSsl = [bool]$SmtpUseSsl
        if ($SmtpCredential) { $smtp.Credentials = $SmtpCredential.GetNetworkCredential() }
        $smtp.Send($message)
    }
    finally {
        $message.Dispose()
        $smtp.Dispose()
    }
    "Report sent to $($MailTo -join ', ')"
}

# Takes a screenshot of the report with Edge or Chrome (replaces html2img.py and wkhtmltopdf)
function Convert-HtmlToImage([string]$HtmlPath, [string]$ImagePath, [int]$SiteCount) {
    $candidates = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
        '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge'
    )
    $browser = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $browser) {
        $browser = Get-Command msedge, microsoft-edge, google-chrome, chromium, chromium-browser `
            -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty Source
    }
    if (-not $browser) { return $false }

    if (Test-Path -LiteralPath $ImagePath) { Remove-Item -LiteralPath $ImagePath }
    # A separate profile keeps this apart from any browser window already open
    $userData = Join-Path ([IO.Path]::GetTempPath()) "jota-cert-checker-$([guid]::NewGuid())"
    $height = 400 + 42 * $SiteCount
    $url = (New-Object System.Uri($HtmlPath, [UriKind]::Absolute)).AbsoluteUri
    try {
        $process = Start-Process -FilePath $browser -PassThru -ArgumentList @(
            '--headless', '--disable-gpu', '--hide-scrollbars', '--no-first-run'
            "--window-size=900,$height"
            "`"--user-data-dir=$userData`""
            "`"--screenshot=$ImagePath`""
            "`"$url`""
        )
        if (-not $process.WaitForExit(60000)) { $process.Kill() }
    }
    finally {
        Remove-Item -LiteralPath $userData -Recurse -Force -ErrorAction SilentlyContinue
    }
    Test-Path -LiteralPath $ImagePath
}

function Invoke-SlackApi([string]$Method, [hashtable]$Body) {
    $response = Invoke-RestMethod -Method Post -Uri "https://slack.com/api/$Method" -Body $Body `
        -Headers @{ Authorization = "Bearer $SlackToken" }
    if (-not $response.ok) { throw "Slack $Method failed: $($response.error)" }
    $response
}

# Slack retired files.upload, used by the original; this is its replacement
function Send-SlackReport([string]$Path) {
    $file = Get-Item -LiteralPath $Path
    $upload = Invoke-SlackApi 'files.getUploadURLExternal' @{ filename = $file.Name; length = $file.Length }
    $null = Invoke-RestMethod -Method Post -Uri $upload.upload_url -InFile $file.FullName `
        -ContentType 'application/octet-stream'
    $files = ConvertTo-Json -Compress -InputObject @(@{ id = $upload.file_id; title = 'SSL certs expiration check' })
    $null = Invoke-SlackApi 'files.completeUploadExternal' @{ files = $files; channel_id = $SlackChannel }
    "Report sent to Slack channel $SlackChannel"
}

#
# MAIN
#

if ($Help -or -not $SiteList) {
    Show-Usage
    return
}

# Look in the current folder first, then next to the script
$listPath = $SiteList
if (-not (Test-Path -LiteralPath $listPath -PathType Leaf)) { $listPath = Join-Path $PSScriptRoot $SiteList }
if (-not (Test-Path -LiteralPath $listPath -PathType Leaf)) { throw "Site list not found: $SiteList" }
$sites = @(Get-Content -LiteralPath $listPath | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') })
if (-not $sites) { throw "Site list is empty: $SiteList" }

$now = [datetime]::UtcNow
if ($PSVersionTable.PSVersion.Major -lt 6) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor
        [Net.SecurityProtocolType]::Tls12
}

if ($Output -eq 'terminal') {
    if ($MailTo) { Write-Warning 'Mail option is only used with HTML mode' }
    if ($SlackChannel) { Write-Warning 'Slack option is only used with HTML mode' }
    Write-TerminalReport $sites
    return
}

if ($SlackChannel -and -not $SlackToken) { throw 'Set the slack_token environment variable to use -s' }

$htmlPath = Resolve-OutputPath $HtmlFile
$html = New-HtmlReport $sites
[IO.File]::WriteAllText($htmlPath, $html, (New-Object Text.UTF8Encoding $false))
"Report saved to $htmlPath"

if ($MailTo) { Send-MailReport $html }

if ($SlackChannel) {
    $imgPath = Resolve-OutputPath $ImgFile
    if (Convert-HtmlToImage $htmlPath $imgPath $sites.Count) {
        Send-SlackReport $imgPath
    }
    else {
        Write-Warning 'Could not create the image with Edge or Chrome; sending the HTML file instead'
        Send-SlackReport $htmlPath
    }
}
