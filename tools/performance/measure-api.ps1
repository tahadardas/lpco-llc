param(
    [Parameter(Mandatory = $true)]
    [string]$BaseUrl,
    [string[]]$Paths = @(
        '/wp-json/dms/v2/health',
        '/wp-json/dms/v1/catalog-version',
        '/wp-json/dms/v2/home-bootstrap?guest=1'
    ),
    [ValidateRange(1, 1000)]
    [int]$Samples = 30,
    [string]$BearerToken = '',
    [string]$OutputPath = ''
)

$ErrorActionPreference = 'Stop'
$base = $BaseUrl.TrimEnd('/')
$headers = @{ Accept = 'application/json' }
if ($BearerToken.Trim() -ne '') {
    $headers.Authorization = "Bearer $BearerToken"
}

function Get-Percentile([double[]]$Values, [double]$Percentile) {
    if ($Values.Count -eq 0) { return 0 }
    $sorted = @($Values | Sort-Object)
    $index = [Math]::Ceiling(($Percentile / 100) * $sorted.Count) - 1
    return [Math]::Round($sorted[[Math]::Max(0, $index)], 2)
}

$results = foreach ($path in $Paths) {
    $durations = [System.Collections.Generic.List[double]]::new()
    $payloads = [System.Collections.Generic.List[double]]::new()
    $errors = 0

    for ($sample = 1; $sample -le $Samples; $sample++) {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $response = Invoke-WebRequest -Uri "$base$path" -Headers $headers -Method Get -UseBasicParsing
            $stopwatch.Stop()
            $durations.Add($stopwatch.Elapsed.TotalMilliseconds)
            $payloadHeader = $response.Headers['X-Payload-Bytes']
            $payloads.Add($(if ($payloadHeader) { [double]$payloadHeader } else { [Text.Encoding]::UTF8.GetByteCount($response.Content) }))
            if ([int]$response.StatusCode -ge 400) { $errors++ }
        } catch {
            $stopwatch.Stop()
            $durations.Add($stopwatch.Elapsed.TotalMilliseconds)
            $payloads.Add(0)
            $errors++
        }
    }

    [pscustomobject]@{
        path = $path
        samples = $Samples
        errors = $errors
        error_rate = [Math]::Round($errors / $Samples, 4)
        p50_ms = Get-Percentile $durations.ToArray() 50
        p95_ms = Get-Percentile $durations.ToArray() 95
        max_ms = [Math]::Round(($durations | Measure-Object -Maximum).Maximum, 2)
        average_payload_bytes = [Math]::Round(($payloads | Measure-Object -Average).Average, 0)
    }
}

$json = $results | ConvertTo-Json -Depth 4
if ($OutputPath.Trim() -ne '') {
    $json | Set-Content -LiteralPath $OutputPath -Encoding utf8
}
$json

