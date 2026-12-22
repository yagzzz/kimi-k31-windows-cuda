param(
    [ValidateSet('Durum','Test','Indir','Dogrula','Sohbet','Olc','Karsilastir','Menu')]
    [string]$Islem = 'Durum',
    [string]$Model,
    [ValidateRange(1,4096)][int]$Token = 768,
    [ValidateSet('none','low','high','max')][string]$Dusunme = 'high',
    [ValidateRange(0,128)][int]$Threads = 0,
    [switch]$Cpu,
    [switch]$Yeni
)
$ErrorActionPreference = 'Stop'
$revision = '0cd69a6683b54efb224f75cc78f88d40a760f36e'
$baseUrl = "https://huggingface.co/OBLITERATUS/Kimi-K3.1-Pro-OBLITERATED/resolve/$revision"
$manifest = Join-Path $PSScriptRoot 'model-files.json'
$manifestHash = '5a426c89cdf2b9a8e8925450cf16df5a592692a21c8036cc8113f784ee89badb'
$stateDir = Join-Path $PSScriptRoot '.local'
$exe = Join-Path $PSScriptRoot 'bin/kimi.exe'
$settings = Join-Path $PSScriptRoot 'model-path.txt'
function Assert-KimiPath([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $entry = Get-Item -LiteralPath $Path -Force
        if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $entry.LinkType -eq 'HardLink') {
            throw "Baglanti kabul edilmiyor. Normal bir dosya veya klasor secin. $Path"
        }
    }
}

function Assert-KimiEngine {
    if (![Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64') {
        throw 'Windows x64 ve AVX2/FMA destekli bir islemci gerekiyor.'
    }
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) {
        $buildScript = Join-Path $PSScriptRoot 'Derle.ps1'
        if (!(Test-Path -LiteralPath $buildScript) -or !(Get-Command gcc.exe -CommandType Application -ErrorAction SilentlyContinue)) {
            throw 'bin\kimi.exe yok. Windows x64 paketinin tamamini ayiklayin veya MinGW-w64 GCC ile Derle.ps1 calistirin.'
        }
        Write-Host 'Ilk calistirma. Windows motoru derleniyor...'
        & $buildScript
    }
    foreach ($name in 'kimi.exe','test_k31.exe','k3_model.exe') {
        $file = Join-Path $PSScriptRoot "bin/$name"
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Paket eksik. Yeniden ayiklayin veya derleyin. $name" }
    }
}

function Stop-KimiEngine([int]$Code) {
    switch ($Code) {
        1 { throw 'Motor durdu. Yukaridaki RAM veya dosya uyarilarini kontrol edin. -Token 128 veya -Cpu ile deneyin.' }
        2 { throw 'Gecersiz ayar, model veya sohbet gecmisi. Dogrula komutunu ya da -Yeni secenegini deneyin.' }
        3 { throw 'Sonuc yazilamadi. Disk alanini ve klasor yazma izinlerini kontrol edin.' }
        4 { throw 'Uzman agirliklari okunamadi. Sonuc gecersiz. Modeli Dogrula ile kontrol edin.' }
        5 { throw 'Islem durduruldu. Yarim kalan olcum kullanilmadi.' }
        -1073741795 { throw 'Islemci bu derlemeyi desteklemiyor. AVX2 ve FMA destekli x64 CPU gerekiyor.' }
        default { throw "Motor beklenmedik sekilde durdu (kod $Code). Test -Cpu ile donanimi kontrol edin." }
    }
}

function Show-KimiStatus {
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host "Kimi K3.1 Pro OBLITERATED    |    $cpuName    |    $Threads CPU threads"
    Write-Host ("Kullanilabilir RAM  {0:N1} GiB" -f ($os.FreePhysicalMemory / 1MB))
    $smi = Join-Path $env:SystemRoot 'System32/nvidia-smi.exe'
    if (Test-Path -LiteralPath $smi) {
        & $smi --query-gpu=name,memory.free,compute_cap --format=csv,noheader | Out-Host
    }
    Write-Host "Model klasoru  $Model"
    $needed = 0L
    $present = 0
    foreach ($item in $items) {
        $file = Join-Path $Model $item.name
        if (Test-Path -LiteralPath $file -PathType Leaf) {
            if ((Get-Item -LiteralPath $file).Length -eq $item.size) { $present++; continue }
            Write-Host "Boyut uyusmuyor  $file"
        }
        $needed += [long]$item.size
        if (Test-Path -LiteralPath "$file.part" -PathType Leaf) {
            $needed -= [Math]::Min([long]$item.size,(Get-Item -LiteralPath "$file.part").Length)
        }
    }
    Write-Host ("Boyutu eslesen dosya  {0}/{1}    Kalan  {2:N2} GB" -f $present,$items.Count,($needed / 1e9))
    foreach ($disk in Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Name.Length -eq 1 }) {
        Write-Host ("{0}  {1:N1} GB bos" -f $disk.Root,($disk.Free / 1e9))
    }
    return $needed
}

function Get-KimiDigest([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $fileStream = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read,
            [IO.FileShare]::Read, 1048576, [IO.FileOptions]::SequentialScan)
        try {
            return [BitConverter]::ToString($sha.ComputeHash($fileStream)).Replace('-','')
        } finally { $fileStream.Dispose() }
    } finally { $sha.Dispose() }
}

function Confirm-KimiFile($Item, [string]$Path) {
    $actual = Get-Item -LiteralPath $Path
    if ($actual.Length -ne $Item.size) { throw "Eksik veya yanlis boyutlu dosya  $Path" }
    if ((Get-KimiDigest $Path) -ne $Item.sha256) {
        throw "SHA256 uyusmuyor. Dosyayi kontrol edip klasor disina tasiyin ve Indir komutunu yineleyin. $Path"
    }
}

function Sync-KimiFiles([bool]$Download) {
    $receipt = Join-Path $stateDir "verified-$revision.json"
    $known = @{}
    foreach ($path in $receipt,"$receipt.tmp","$receipt.prev") { Assert-KimiPath $path }
    if ($Islem -ne 'Dogrula' -and (Test-Path -LiteralPath $receipt)) {
        try {
            $saved = Get-Content -LiteralPath $receipt -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($row in $saved) { if ($row.root -ceq $Model) { $known[$row.name] = $row } }
        } catch {
            Write-Host 'Dogrulama kaydi okunamadi. Dosyalar tekrar denetlenecek.'
            $known = @{}
        }
    }
    $shards = Get-ChildItem -LiteralPath $Model -File -Force -Filter '*.safetensors'
    foreach ($shard in $shards) {
        if ($shard.Name -notin $items.name) { throw "Farkli modele ait dosya  $($shard.Name)" }
    }
    $i = 0
    foreach ($item in $items) {
        $i++
        $name = $item.name
        $path = Join-Path $Model $name
        $partial = "$path.part"
        Assert-KimiPath $path
        Assert-KimiPath $partial
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
            if (!$Download) { throw "Eksik dosya  $name" }
            Write-Host "[$i/$($items.Count)] $name"
            if (!(Test-Path -LiteralPath $partial) -or (Get-Item -LiteralPath $partial).Length -lt $item.size) {
                $curl = Join-Path $env:SystemRoot 'System32/curl.exe'
                & $curl -q --proto '=https' --proto-redir '=https' --fail --location --retry 5 --retry-delay 3 --connect-timeout 30 --speed-limit 1024 --speed-time 120 --continue-at - --output $partial "$baseUrl/$name"
                if ($LASTEXITCODE) { throw "Indirme kesildi. Indir komutuyla devam edebilirsiniz. $name" }
            }
            Confirm-KimiFile $item $partial
            [IO.File]::Move($partial, $path)
        } else {
            $file = Get-Item -LiteralPath $path
            $old = $known[$name]
            if ($old -and $file.Length -eq $item.size -and $old.hash -eq $item.sha256 -and
                $old.time -eq $file.LastWriteTimeUtc.Ticks.ToString()) { continue }
            Write-Host "[$i/$($items.Count)] SHA256  $name"
            Confirm-KimiFile $item $path
        }
        $known[$name] = @{root=$Model;name=$name;hash=$item.sha256;time=(Get-Item -LiteralPath $path).LastWriteTimeUtc.Ticks.ToString()}
        $json = ConvertTo-Json -InputObject @($known.Values)
        [IO.File]::WriteAllText("$receipt.tmp", $json)
        if ([IO.File]::Exists($receipt)) { [IO.File]::Replace("$receipt.tmp",$receipt,"$receipt.prev") }
        else { [IO.File]::Move("$receipt.tmp",$receipt) }
    }
    Write-Host "$($items.Count) dosya dogrulandi."
}

function Compare-KimiRuns($Reference, $Hybrid, [switch]$CheckOnly) {
    $a = $Reference.Info
    $b = $Hybrid.Info
    if ($a.cuda_gemv -ne 0 -or $a.cuda_restores -ne 0 -or $b.cuda_disabled -or
        $b.cuda_gemv -le 0 -or $b.cuda_restores -le 0 -or $b.cuda_cached_bytes -le 0) {
        throw 'Karsilastirma gecersiz. CUDA islemi ve onbellek kullanimi dogrulanamadi.'
    }
    if ($a.trunk_pinned_layers -ne $b.trunk_pinned_layers -or $a.ultra_low_memory -ne $b.ultra_low_memory) {
        throw 'RAM kullanimi iki kosuda degisti. Diger programlari kapatip yeniden deneyin.'
    }
    if (($a.prompt_ids -join ',') -ne ($b.prompt_ids -join ',') -or
        ($a.generated_ids -join ',') -ne ($b.generated_ids -join ',') -or
        !$Reference.Hash -or $Reference.Hash -ne $Hybrid.Hash) {
        throw 'Tokenlar veya ilk adim skorlari farkli. Bu sonuclari hiz karsilastirmasi icin kullanmayin.'
    }
    if (!$CheckOnly) {
        if ($a.decode_seconds_per_token -le 0 -or $b.decode_seconds_per_token -le 0) {
            throw 'Olcum suresi yetersiz.'
        }
        $ratio = $a.decode_seconds_per_token / $b.decode_seconds_per_token
        Write-Host 'Ayni girdi, ayni ilk adim skorlari ve ayni 3 token.'
        Write-Host ('Ilk adim sonrasi CPU {0:N3} sn/token    CPU + CUDA {1:N3} sn/token' -f $a.decode_seconds_per_token,$b.decode_seconds_per_token)
        Write-Host ('CUDA destekli uretim hizi / CPU hizi = {0:N3}x. 1 ustu CUDA daha hizli. Kisa test, 2 token.' -f $ratio)
    }
}

function Invoke-KimiMeasurement([string[]]$BaseOptions, [bool]$UseGpu) {
    $env:K31_GPU = if ($UseGpu) { '1' } else { '0' }
    $result = if ($UseGpu) { 'kimi-benchmark.json' } else { 'kimi-benchmark-cpu.json' }
    $tmp = 'kimi-run-' + [guid]::NewGuid()
    $json = "$tmp.json"
    $bin = "$tmp.bin"
    $params = $BaseOptions + @('--prompt','The capital of France is','--gen','3','--out',$json,'--dump-logits',$bin)
    try {
        & $exe @params | Out-Host
        if ($LASTEXITCODE) { Stop-KimiEngine $LASTEXITCODE }
        $report = Get-Content -LiteralPath $json -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($report.layers_completed -ne 93 -or $report.expert_drops -ne 0 -or $report.interrupted -or
            @($report.generated_ids).Count -ne 3 -or (Get-Item -LiteralPath $bin).Length -ne 655360) {
            throw 'Gecersiz olcum. 93 katman, 3 token ve 163840 ilk adim skoru gerekli.'
        }
        $hash = Get-KimiDigest (Get-Item -LiteralPath $bin).FullName
        $report | Add-Member -NotePropertyName first_logits_sha256 -NotePropertyValue $hash
        $report | Add-Member -NotePropertyName cuda_requested -NotePropertyValue $UseGpu
        [IO.File]::WriteAllText((Get-Item -LiteralPath $json).FullName, ($report | ConvertTo-Json -Depth 5))
        Move-Item -LiteralPath $json -Destination $result -Force
        $backend = 'CPU'
        if ($report.cuda_gemv -gt 0 -and !$report.cuda_disabled) { $backend = 'CPU + CUDA' }
        elseif ($UseGpu) {
            $backend = if ($report.cuda_gemv -gt 0) { 'CUDA kesildi, CPU ile tamamlandi' } else { 'CPU, CUDA kullanilmadi' }
        }
        Write-Host ('{0}    Ilk adim {1:N3} sn    Sonraki tokenlar {2:N3} sn/token    {3}' -f $backend,$report.first_step_seconds,$report.decode_seconds_per_token,$result)
        return [pscustomobject]@{Info=$report; Hash=$hash}
    } finally {
        foreach ($file in $json,$bin) {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        }
    }
}

function Test-KimiStream {
    # Synthetic weights. A private directory avoids stale results on reruns.
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ("kimi-test-" + [guid]::NewGuid())
    [void][IO.Directory]::CreateDirectory($scratch)
    $env:K31_AUTOFIT = '0'
    Push-Location -LiteralPath "$PSScriptRoot/tests/fixtures/win93"
    try {
        $hash = $null
        $modes = @('resident','stream','ultra')
        if (!$Cpu) { $modes += 'hybrid' }
        foreach ($mode in $modes) {
            $env:K31_GPU = if ($Cpu -or $mode -in 'resident','stream') { '0' } else { '1' }
            $json = Join-Path $scratch 'result.json'
            $bin = Join-Path $scratch 'logits.bin'
            $options = @('.','--threads','4','--cache-gb','0.001','--incremental','--gen','3',
                         '--ids','2,5,7','--out',$json,'--dump-logits',$bin)
            if ($mode -ne 'resident') { $options += @('--stream-shards','--trunk-gb','0.0005') }
            if ($mode -eq 'ultra') { $options += '--ultra-low-memory' }
            & $exe @options | Out-Null
            if ($LASTEXITCODE) { throw "93 katman testi basarisiz ($mode)" }
            $report = Get-Content -LiteralPath $json -Raw | ConvertFrom-Json
            $actual = Get-KimiDigest $bin
            if ($report.layers_completed -ne 93 -or $report.expert_drops -ne 0 -or
                ($report.generated_ids -join ',') -ne '58,58,84' -or ($hash -and $actual -ne $hash)) {
                throw "Sentetik modelde sonuc farkli ($mode)"
            }
            $hash = $actual
            if ($mode -eq 'stream') { $reference = [pscustomobject]@{Info=$report; Hash=$actual} }
            if ($mode -eq 'hybrid') {
                Compare-KimiRuns $reference ([pscustomobject]@{Info=$report; Hash=$actual}) -CheckOnly
            }
            Remove-Item -LiteralPath $json,$bin
        }
        Write-Host "PASS 93 katmanli sentetik model. $($modes.Count) modda ayni tokenlar ve ilk adimda ayni 256 logit."
    } finally {
        Pop-Location
        foreach ($file in 'result.json','logits.bin') {
            $path = Join-Path $scratch $file
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
        }
        Remove-Item -LiteralPath $scratch
    }
}

function Invoke-Kimi {
    $env:OMP_NUM_THREADS = "$Threads"
    $env:OMP_WAIT_POLICY = 'PASSIVE'
    $env:K31_LIVE = '1'
    $env:K31_AUTOFIT = '1'
    $env:K31_GPU = if ($Cpu) {'0'} else {'1'}
    $free = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory * 1024.0 / 1e9
    $reserve = 4.7 + 0.65 + 0.6 + 2.5 + ($Token + 384) * 0.0031
    $budget = [Math]::Floor(($free - $reserve) * 10) / 10
    $options = @('.', '--tok', '.', '--stream-shards','--incremental','--threads',"$Threads",'--cache-gb','0.6')
    if ($budget -lt 4.9) {
        $options += '--ultra-low-memory'
        $budget += 4.4
    }
    if ($budget -lt 2.5) { throw 'RAM yetersiz. Diger uygulamalari kapatip yeniden deneyin.' }
    $options += @('--trunk-gb', $budget.ToString('0.0',[Globalization.CultureInfo]::InvariantCulture))
    Push-Location -LiteralPath $Model
    try {
        if ($Islem -eq 'Karsilastir') {
            if ($Cpu) { throw 'Karsilastir icin -Cpu secenegini kaldirin.' }
            Write-Host 'Once CPU, ardindan ayni ayarlarla CPU + CUDA deneniyor.'
            $reference = Invoke-KimiMeasurement $options $false
            $hybrid = Invoke-KimiMeasurement $options $true
            Compare-KimiRuns $reference $hybrid
            return
        }
        if ($Islem -eq 'Olc') {
            $null = Invoke-KimiMeasurement $options (!$Cpu)
            return
        }
        if ($Islem -eq 'Sohbet') {
            if ($Yeni -and (Test-Path -LiteralPath 'sohbet.jsonl')) {
                Move-Item -LiteralPath 'sohbet.jsonl' -Destination ("sohbet-"+[guid]::NewGuid()+".jsonl")
            }
            $options += @('--chat','--history','sohbet.jsonl','--gen',"$Token",'--temperature','0.95','--top-p','0.95')
            if ($Dusunme -eq 'none') { $options += '--no-think' }
            else { $options += @('--thinking-effort',$Dusunme) }
            Write-Host 'Sohbeti sifirlamak icin /reset, cikmak icin /exit'
        }
        & $exe @options
        if ($LASTEXITCODE -eq 5 -and $Islem -eq 'Sohbet') {
            throw "Yanita $Token token yetmedi. Son sorunuz kayitli. Tekrar denemek icin -Token degerini artirin veya -Dusunme none kullanin. Yeni sohbet icin -Yeni ekleyin."
        }
        if ($LASTEXITCODE) { Stop-KimiEngine $LASTEXITCODE }
    } finally { Pop-Location }
}

$oldInput = [Console]::InputEncoding
$oldOutput = [Console]::OutputEncoding
$oldGpu = $env:K31_GPU
$oldLive = $env:K31_LIVE
$oldFit = $env:K31_AUTOFIT
$oldTitle = [Console]::Title
$oldThreads = $env:OMP_NUM_THREADS
$oldWait = $env:OMP_WAIT_POLICY
try {
    [Console]::InputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $processors = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)
    $cpuName = if ($processors.Count) { $processors[0].Name.Trim() } else { 'x64' }
    if (!$Threads) {
        $cores = [int]($processors | Measure-Object NumberOfCores -Sum).Sum
        if (!$cores) { $cores = [Environment]::ProcessorCount }
        $Threads = [Math]::Max(1, [Math]::Min(12, $cores))
    }
    if ((Get-KimiDigest $manifest) -ne $manifestHash) {
        throw 'model-files.json dogrulanamadi. Ayni surumun orijinal dosyasini geri yukleyin.'
    }
    $items = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    Assert-KimiPath $settings
    if (!$Model -and (Test-Path -LiteralPath $settings)) {
        $Model = ([string](Get-Content -LiteralPath $settings -Raw -Encoding UTF8)).Trim()
    }
    if (!$Model) { $Model = Join-Path $PSScriptRoot 'model' }
    $menu = $Islem -eq 'Menu'
    if ($Islem -eq 'Menu') {
        $null = Show-KimiStatus
        Write-Host "1  Test     2  Modeli indir veya devam et     3  Dogrula     4  Sohbet"
        Write-Host "5  Hiz olc     6  CPU ve CUDA karsilastir     0  Cikis"
        $choice = Read-Host 'Secim'
        if ($choice -notmatch '^[1-6]$') { return }
        $Islem = @('Durum','Test','Indir','Dogrula','Sohbet','Olc','Karsilastir')[[int]$choice]
        if ($choice -ne '1') {
            $selected = Read-Host "Model klasoru (Enter = $Model)"
            if ($selected) { $Model = $selected.Trim('"') }
        }
    }
    if ($Islem -eq 'Test') {
        Assert-KimiEngine
        $env:OMP_NUM_THREADS = "$Threads"
        Push-Location -LiteralPath $PSScriptRoot
        try {
            & "$PSScriptRoot/bin/k3_model.exe" tests/fixtures
            if ($LASTEXITCODE) { throw 'Referans model testi basarisiz' }
        } finally { Pop-Location }
        & "$PSScriptRoot/bin/test_k31.exe"
        if ($LASTEXITCODE) { throw 'DSA testi basarisiz' }
        if (!$Cpu) {
            & $exe --cuda-test
            if ($LASTEXITCODE) {
                if (!$menu) { throw 'CUDA testi basarisiz. NVIDIA surucusunu kontrol edin veya -Cpu secenegini kullanin.' }
                Write-Host 'CUDA testi basarisiz. Yalnizca CPU testlerine devam ediliyor.' -ForegroundColor Yellow
                $Cpu = $true
            }
        }
        Test-KimiStream
        return
    }
    $Model = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Model)
    Assert-KimiPath $Model
    if ($Islem -ne 'Durum' -and ($Model.TrimEnd('\') -eq $PSScriptRoot.TrimEnd('\') -or
        $Model.TrimEnd('\') -eq [IO.Path]::GetPathRoot($Model).TrimEnd('\'))) {
        throw 'Model icin ayri bir klasor secin. Ornek D:\Kimi31'
    }
    $remaining = Show-KimiStatus
    if ($Islem -eq 'Durum') { return }
    if ($Islem -eq 'Indir') {
        $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Model))
        if (!$drive.IsReady) { throw 'Secilen disk hazir degil. Surucu harfini kontrol edin.' }
        if ($drive.DriveFormat -eq 'FAT32') { throw 'FAT32 buyuk parcalari desteklemiyor. NTFS disk secin.' }
        if ($remaining -gt $drive.AvailableFreeSpace) {
            throw ("Hedef diskte {0:N1} GB daha gerekli. Indirme baslatilmadi." -f (($remaining-$drive.AvailableFreeSpace)/1e9))
        }
        Assert-KimiEngine
        [void][IO.Directory]::CreateDirectory($Model)
    } elseif ($remaining -gt 0 -or !(Test-Path -LiteralPath $Model -PathType Container)) {
        throw 'Model eksik. Indir ile kurulumu tamamlayin.'
    } else { Assert-KimiEngine }
    Assert-KimiPath $stateDir
    [void][IO.Directory]::CreateDirectory($stateDir)
    $lockFile = Join-Path $Model '.kimi.lock'
    Assert-KimiPath $lockFile
    foreach ($name in 'sohbet.jsonl','kimi-benchmark.json','kimi-benchmark-cpu.json') {
        Assert-KimiPath (Join-Path $Model $name)
    }
    try { $guard = [IO.File]::Open($lockFile,'OpenOrCreate','ReadWrite','None') }
    catch [IO.IOException] { throw 'Model klasoru kilitli veya yazilamiyor. Acik Kimi pencerelerini ve izinleri kontrol edin.' }
    try {
        Sync-KimiFiles ($Islem -eq 'Indir')
        if ($Islem -in 'Indir','Dogrula') {
            Push-Location -LiteralPath $Model
            try {
                & "$PSScriptRoot/bin/test_k31.exe" config.json . --layout
                if ($LASTEXITCODE) { throw 'Model yapisi motor ile uyusmuyor.' }
            } finally { Pop-Location }
        }
        Set-Content -LiteralPath $settings -Value $Model -Encoding UTF8
        if ($Islem -in 'Sohbet','Olc','Karsilastir') { Invoke-Kimi }
    } finally { $guard.Dispose() }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
} finally {
    [Console]::InputEncoding = $oldInput
    [Console]::OutputEncoding = $oldOutput
    $env:K31_GPU = $oldGpu
    $env:K31_LIVE = $oldLive
    $env:K31_AUTOFIT = $oldFit
    if ($oldTitle) { [Console]::Title = $oldTitle }
    $env:OMP_NUM_THREADS = $oldThreads
    $env:OMP_WAIT_POLICY = $oldWait
}
