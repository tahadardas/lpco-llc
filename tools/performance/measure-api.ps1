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
    [ValidateRange(0, 100)]
    [int]$WarmupSamples = 3,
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

function Get-HeaderNumber($Headers, [string]$Name) {
    $value = $Headers[$Name]
    if ($null -eq $value) { return $null }
    if ($value -is [System.Array]) { $value = $value[0] }
    if ($value -is [System.Collections.IList] -and $value.Count -gt 0) { $value = $value[0] }
    $number = 0.0
    if ([double]::TryParse(
        [string]$value,
        [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [ref]$number
    )) {
        return $number
    }
    return $null
}

function Get-HeaderText($Headers, [string]$Name) {
    $value = $Headers[$Name]
    if ($null -eq $value) { return '' }
    if ($value -is [System.Array]) { $value = $value[0] }
    if ($value -is [System.Collections.IList] -and $value.Count -gt 0) { $value = $value[0] }
    return [string]$value
}

$results = foreach ($path in $Paths) {
    $durations = [System.Collections.Generic.List[double]]::new()
    $payloads = [System.Collections.Generic.List[double]]::new()
    $queryCounts = [System.Collections.Generic.List[double]]::new()
    $databaseDurations = [System.Collections.Generic.List[double]]::new()
    $applicationDurations = [System.Collections.Generic.List[double]]::new()
    $errors = 0
    $apiErrors = 0
    $invalidContentTypes = 0

    for ($warmup = 0; $warmup -lt $WarmupSamples; $warmup++) {
        try {
            Invoke-WebRequest -Uri "$base$path" -Headers $headers -Method Get -UseBasicParsing | Out-Null
        } catch {
            # Warmup failures are excluded from samples and will recur in measured requests.
        }
    }

    for ($sample = 1; $sample -le $Samples; $sample++) {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $response = Invoke-WebRequest -Uri "$base$path" -Headers $headers -Method Get -UseBasicParsing
            $stopwatch.Stop()
            $durations.Add($stopwatch.Elapsed.TotalMilliseconds)
            $payloadHeader = Get-HeaderNumber $response.Headers 'X-Payload-Bytes'
            $payloads.Add($(if ($null -ne $payloadHeader) { $payloadHeader } else { [Text.Encoding]::UTF8.GetByteCount($response.Content) }))
            $queryHeader = Get-HeaderNumber $response.Headers 'X-DMS-Benchmark-Queries'
            if ($null -ne $queryHeader) { $queryCounts.Add($queryHeader) }
            $databaseHeader = Get-HeaderNumber $response.Headers 'X-DMS-Benchmark-DB-MS'
            if ($null -ne $databaseHeader) { $databaseDurations.Add($databaseHeader) }
            $applicationHeader = Get-HeaderNumber $response.Headers 'X-DMS-Benchmark-App-MS'
            if ($null -ne $applicationHeader) { $applicationDurations.Add($applicationHeader) }
            $contentType = Get-HeaderText $response.Headers 'Content-Type'
            if ($contentType -notmatch '^application/json(?:;|$)') { $invalidContentTypes++ }
            try {
                $decoded = $response.Content.TrimStart([char]0xFEFF) | ConvertFrom-Json -ErrorAction Stop
                if ($decoded -isnot [System.Array] -and $decoded.code -and $decoded.data.status -ge 400) {
                    $apiErrors++
                }
            } catch {
                # Non-JSON payload validity is recorded through the content type counter.
            }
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
        api_error_responses = $apiErrors
        invalid_content_type_responses = $invalidContentTypes
        p50_ms = Get-Percentile $durations.ToArray() 50
        p95_ms = Get-Percentile $durations.ToArray() 95
        max_ms = [Math]::Round(($durations | Measure-Object -Maximum).Maximum, 2)
        average_payload_bytes = [Math]::Round(($payloads | Measure-Object -Average).Average, 0)
        average_query_count = $(if ($queryCounts.Count -gt 0) { [Math]::Round(($queryCounts | Measure-Object -Average).Average, 2) } else { $null })
        average_database_ms = $(if ($databaseDurations.Count -gt 0) { [Math]::Round(($databaseDurations | Measure-Object -Average).Average, 2) } else { $null })
        average_application_ms = $(if ($applicationDurations.Count -gt 0) { [Math]::Round(($applicationDurations | Measure-Object -Average).Average, 2) } else { $null })
    }
}

$json = $results | ConvertTo-Json -Depth 4
if ($OutputPath.Trim() -ne '') {
    $json | Set-Content -LiteralPath $OutputPath -Encoding utf8
}
$json

