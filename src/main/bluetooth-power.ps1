[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ErrorActionPreference = 'Stop'
$levels = foreach ($device in Get-PnpDevice -PresentOnly) {
  if ($device.InstanceId -notmatch '^(BTHENUM|BTHLE|BTHLEDEVICE|BTHHFENUM)\\') { continue }
  $value = Get-PnpDeviceProperty -InstanceId $device.InstanceId -KeyName '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2' -ErrorAction SilentlyContinue
  if ($value.Type -eq 'Byte' -and $value.Data -le 100 -and $device.FriendlyName) {
    [pscustomobject]@{ name = $device.FriendlyName; pct = [int]$value.Data }
  }
}
ConvertTo-Json -InputObject @($levels | Where-Object { $_ } | Sort-Object name,pct -Unique) -Compress
