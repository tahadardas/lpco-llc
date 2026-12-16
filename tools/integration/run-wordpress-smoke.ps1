param(
    [string]$PluginPath = "D:\lpco-llc-main\wp\dms-ecom-complete-v7-enhanced-fixed - NEW20-7-2025 (3) (2) (1)",
    [switch]$KeepEnvironment,
    [switch]$SkipSmoke,
    [switch]$EnableBenchmarkMetrics,
    [ValidateRange(0, 65535)]
    [int]$HostPort = 0
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $PluginPath -PathType Container)) {
    throw "Plugin directory not found: $PluginPath"
}

$runId = "$(Get-Date -Format 'yyyyMMddHHmmss')-$PID"
$network = "lpco-ci-net-$runId"
$databaseContainer = "lpco-ci-db-$runId"
$wordpressContainer = "lpco-ci-wp-$runId"
$databaseVolume = "lpco-ci-dbdata-$runId"
$wordpressVolume = "lpco-ci-wpdata-$runId"
$artifactDirectory = "D:\lpco-llc-main\build\integration"
$wpCliPhar = Join-Path $artifactDirectory 'wp-cli-2.12.0.phar'
$wpCliChecksum = Join-Path $artifactDirectory 'wp-cli-2.12.0.phar.sha512'
$smokeScript = "D:\lpco-llc-main\tools\integration\wordpress-smoke.php"

function Invoke-Docker {
    $dockerArguments = @($args)
    & docker @dockerArguments
    if ($LASTEXITCODE -ne 0) {
        throw "Docker command failed: docker $($dockerArguments -join ' ')"
    }
}

function Remove-LpcoEnvironment {
    docker rm -f $wordpressContainer $databaseContainer 2>$null | Out-Null
    docker network rm $network 2>$null | Out-Null
    docker volume rm $wordpressVolume $databaseVolume 2>$null | Out-Null
}

try {
    New-Item -ItemType Directory -Path $artifactDirectory -Force | Out-Null
    if (-not (Test-Path -LiteralPath $wpCliPhar) -or -not (Test-Path -LiteralPath $wpCliChecksum)) {
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/wp-cli/wp-cli-bundle/releases/download/v2.12.0/wp-cli-2.12.0.phar' -OutFile $wpCliPhar
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/wp-cli/wp-cli-bundle/releases/download/v2.12.0/wp-cli-2.12.0.phar.sha512' -OutFile $wpCliChecksum
    }
    $expectedHash = ((Get-Content -LiteralPath $wpCliChecksum -Raw).Trim() -split '\s+')[0].ToUpperInvariant()
    $actualHash = (Get-FileHash -LiteralPath $wpCliPhar -Algorithm SHA512).Hash.ToUpperInvariant()
    if ($actualHash -ne $expectedHash) {
        throw 'WP-CLI SHA-512 verification failed.'
    }

    Invoke-Docker pull 'mariadb:10.11'
    Invoke-Docker pull 'wordpress:6.7.2-php8.2-apache'
    Invoke-Docker network create $network
    Invoke-Docker volume create $databaseVolume
    Invoke-Docker volume create $wordpressVolume

    Invoke-Docker run -d --name $databaseContainer --network $network --network-alias database `
        -e MARIADB_DATABASE=wordpress_test `
        -e MARIADB_USER=wordpress `
        -e MARIADB_PASSWORD=wordpress `
        -e MARIADB_ROOT_PASSWORD=root `
        --health-cmd 'healthcheck.sh --connect --innodb_initialized' `
        --health-interval 5s --health-timeout 5s --health-retries 20 `
        -v "${databaseVolume}:/var/lib/mysql" `
        'mariadb:10.11'

    $databaseReady = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        $status = docker inspect --format '{{.State.Health.Status}}' $databaseContainer 2>$null
        if ($status -eq 'healthy') {
            $databaseReady = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    if (-not $databaseReady) {
        throw 'Disposable MariaDB did not become healthy.'
    }

    $configExtra = "define('JWT_AUTH_SECRET_KEY', 'ci-only-secret-not-for-production');"
    if ($EnableBenchmarkMetrics) {
        $configExtra += " define('SAVEQUERIES', true);"
    }
    $wordpressArguments = @(
        'run', '-d', '--name', $wordpressContainer,
        '--network', $network,
        '-e', 'WORDPRESS_DB_HOST=database:3306',
        '-e', 'WORDPRESS_DB_USER=wordpress',
        '-e', 'WORDPRESS_DB_PASSWORD=wordpress',
        '-e', 'WORDPRESS_DB_NAME=wordpress_test',
        '-e', "WORDPRESS_CONFIG_EXTRA=$configExtra",
        '-v', "${wordpressVolume}:/var/www/html"
    )
    if ($HostPort -gt 0) {
        $wordpressArguments += @('-p', "${HostPort}:80")
    }
    $wordpressArguments += 'wordpress:6.7.2-php8.2-apache'
    Invoke-Docker @wordpressArguments

    $wordpressReady = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        docker exec $wordpressContainer test -f /var/www/html/wp-config.php 2>$null
        if ($LASTEXITCODE -eq 0) {
            $wordpressReady = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    if (-not $wordpressReady) {
        throw 'Disposable WordPress filesystem did not initialize.'
    }

    Invoke-Docker cp $wpCliPhar "${wordpressContainer}:/tmp/wp-cli.phar"
    Invoke-Docker exec $wordpressContainer php /tmp/wp-cli.phar core install `
        --path=/var/www/html --url=http://localhost --title='LPCO Integration' `
        --admin_user=ci_admin --admin_password='CI-Only-Password-123!' `
        --admin_email=ci@example.test --skip-email --allow-root
    Invoke-Docker exec $wordpressContainer php /tmp/wp-cli.phar plugin install woocommerce `
        --version=9.9.5 --activate --path=/var/www/html --allow-root

    Invoke-Docker exec $wordpressContainer mkdir -p /var/www/html/wp-content/plugins/lpco-commerce
    Invoke-Docker cp "${PluginPath}\." "${wordpressContainer}:/var/www/html/wp-content/plugins/lpco-commerce"
    Invoke-Docker exec $wordpressContainer chown -R www-data:www-data /var/www/html/wp-content/plugins/lpco-commerce
    if ($EnableBenchmarkMetrics) {
        Invoke-Docker exec $wordpressContainer mkdir -p /var/www/html/wp-content/mu-plugins
        Invoke-Docker cp 'D:\lpco-llc-main\tools\performance\wordpress-benchmark-metrics.php' "${wordpressContainer}:/var/www/html/wp-content/mu-plugins/lpco-benchmark-metrics.php"
        Invoke-Docker exec $wordpressContainer chown www-data:www-data /var/www/html/wp-content/mu-plugins/lpco-benchmark-metrics.php
    }
    & docker exec $wordpressContainer php /tmp/wp-cli.phar plugin activate lpco-commerce --path=/var/www/html --allow-root
    if ($LASTEXITCODE -ne 0) {
        & docker exec $wordpressContainer php /tmp/wp-cli.phar plugin is-active lpco-commerce --path=/var/www/html --allow-root
        if ($LASTEXITCODE -ne 0) {
            throw 'LPCO plugin activation failed.'
        }
        Write-Warning 'Plugin activation emitted output but the plugin is active.'
    }
    if (-not $SkipSmoke) {
        Invoke-Docker cp $smokeScript "${wordpressContainer}:/tmp/lpco-wordpress-smoke.php"
        Invoke-Docker exec $wordpressContainer php /tmp/wp-cli.phar eval-file /tmp/lpco-wordpress-smoke.php --path=/var/www/html --allow-root
    }

    Invoke-Docker exec $wordpressContainer php /tmp/wp-cli.phar core version --path=/var/www/html --allow-root
    Invoke-Docker exec $wordpressContainer php /tmp/wp-cli.phar plugin get woocommerce --field=version --path=/var/www/html --allow-root
    Write-Output 'WORDPRESS_INTEGRATION_PASS=True'
} finally {
    if (-not $KeepEnvironment) {
        Remove-LpcoEnvironment
    } else {
        Write-Output "WORDPRESS_CONTAINER=$wordpressContainer"
        Write-Output "DATABASE_CONTAINER=$databaseContainer"
        if ($HostPort -gt 0) {
            Write-Output "WORDPRESS_URL=http://localhost:$HostPort"
        }
    }
}
