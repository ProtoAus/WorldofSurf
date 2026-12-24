# Real FTESurf bootstrap build/provenance. Dot-sourced by release.ps1.
# Never select a pre-existing install executable: rebuild from an explicit source tree.
function Assert-BootstrapEntries ([string[]]$Entries, [string]$Platform) {
    $name = switch ($Platform) { 'win64' { 'WOS-Launcher.exe' }; 'linux64' { 'WOS-Launcher' }; default { throw 'unknown bootstrap platform' } }
    foreach ($required in @($name, 'notices/bootstrap.txt')) {
        if ($Entries -cnotcontains $required) { throw "archive is missing a required bootstrap file: $required" }
    }
}

function Get-BootstrapSource ([string]$Root) {
    if (-not $Root) { throw 'Pass -LauncherRoot (or FTESURF_LAUNCHERROOT) naming the inspected Rust source tree.' }
    $Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)
    foreach ($required in @('Cargo.toml', 'Cargo.lock', 'LICENSE', 'src/ftesurf.rs', 'src/ftesurf_update.rs')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $required) -PathType Leaf)) {
            throw "bootstrap source missing: $required"
        }
    }
    $paths = @('Cargo.toml', 'Cargo.lock', 'LICENSE', 'src')
    foreach ($optional in @('build.rs', 'rust-toolchain', 'rust-toolchain.toml', '.cargo')) {
        if (Test-Path -LiteralPath (Join-Path $Root $optional)) { $paths += $optional }
    }
    # Hash all inputs, including untracked source. Ref alone does not identify a dirty build.
    $lines = foreach ($rel in $paths) {
        $p = Join-Path $Root $rel
        $items = @((Get-Item -LiteralPath $p))
        if ($items[0].PSIsContainer) { $items += @(Get-ChildItem -LiteralPath $p -Recurse -Force) }
        foreach ($item in $items) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'linked bootstrap source is not allowed' }
            if (-not $item.PSIsContainer) {
                $name = $item.FullName.Substring($Root.TrimEnd('\', '/').Length + 1).Replace('\', '/')
                "$name $((Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLower())"
            }
        }
    }
    for ($p = Get-Item -LiteralPath $Root; $null -ne $p; $p = $p.Parent) {
        if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'linked bootstrap root is not allowed' }
    }
    $text = (($lines | Sort-Object) -join "`n") + "`n"
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLower()
    $head = & git -C $Root rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { throw 'bootstrap tree is not an inspected Git checkout' }
    $dirty = @(& git -C $Root status --porcelain --untracked-files=all -- @paths)
    if ($LASTEXITCODE -ne 0) { throw 'cannot inspect bootstrap source status' }
    [ordered]@{ root = $Root; commit = "$head".Trim(); source_sha256 = $hash; dirty_source = $dirty }
}

function Assert-BootstrapGlibc ([string[]]$Versions) {
    if (-not $Versions.Count) { throw 'Linux bootstrap has no measured glibc floor' }
    $floor = ($Versions | ForEach-Object { [version]$_ } | Sort-Object -Descending | Select-Object -First 1).ToString()
    if ([version]$floor -gt [version]'2.31') { throw "Linux archive needs glibc $floor; supported ceiling is 2.31 (host compatibility is not sufficient)" }
    return $floor
}

function Build-Bootstrap ($Source, [string]$Distro = '', [string]$LinuxBuildChroot = '/srv/ftebuild-bullseye') {
    $root = $Source.root
    $onWindows = $env:OS -eq 'Windows_NT'
    if ($Distro -and -not $onWindows) {
        # Linux host: the same Bullseye builder as a plain child process. linux-bootstrap.sh becomes
        # root of its own user/mount/pid namespaces itself when not run as root (no sudo).
        $compiler = @(& rustc -vV)
        if ($LASTEXITCODE -ne 0) { throw 'Linux bootstrap requires rustc/cargo (rustup) on PATH' }
        $toolchain = $compiler[0]
        $target = @($compiler | Where-Object { $_ -like 'host: *' })[0].Substring(6)
        if ($target -ne 'x86_64-unknown-linux-gnu') { throw 'Linux bootstrap requires the glibc x86_64 target' }
        $out = & bash (Join-Path $PSScriptRoot 'linux-bootstrap.sh') $root (Join-Path $root 'target/ftesurf-linux') $LinuxBuildChroot 2>&1
        $code = $LASTEXITCODE
        $binary = Join-Path $root "target/ftesurf-linux/$target/release/WOS-Launcher"
    } elseif ($Distro) {
        $wroot = & wsl.exe -d $Distro --exec wslpath -a -u $root
        if ($LASTEXITCODE -ne 0) { throw 'cannot resolve Linux bootstrap source path' }
        $wroot = "$wroot".Trim()
        $compiler = @(& wsl.exe -d $Distro -u root --exec bash -lc 'rustc -vV')
        if ($LASTEXITCODE -ne 0) { throw 'Linux bootstrap requires rustc/cargo in the selected WSL distro' }
        $toolchain = $compiler[0]
        $target = @($compiler | Where-Object { $_ -like 'host: *' })[0].Substring(6)
        if ($target -ne 'x86_64-unknown-linux-gnu') { throw 'Linux bootstrap requires the glibc x86_64 target' }
        $builder = & wsl.exe -d $Distro --exec wslpath -a -u (Join-Path $PSScriptRoot 'linux-bootstrap.sh')
        if ($LASTEXITCODE -ne 0) { throw 'cannot resolve Linux bootstrap builder path' }
        $out = & wsl.exe -d $Distro -u root --exec bash -lc 'exec bash "$@"' linux-bootstrap "$builder" $wroot "$wroot/target/ftesurf-linux" $LinuxBuildChroot 2>&1
        $code = $LASTEXITCODE
        $binary = Join-Path $root "target/ftesurf-linux/$target/release/WOS-Launcher"
    } else {
        if (-not $onWindows) { throw 'a Linux host cannot build the Windows bootstrap; use Use-PublishedBootstrap' }
        $compiler = @(& rustc -vV)
        if ($LASTEXITCODE -ne 0) { throw 'Windows bootstrap requires rustc/cargo' }
        $toolchain = $compiler[0]
        $target = @($compiler | Where-Object { $_ -like 'host: *' })[0].Substring(6)
        if ($target -notmatch '^x86_64-pc-windows-(msvc|gnu)$') { throw 'Windows bootstrap requires the Windows x86_64 target' }
        Push-Location $root
        try {
            $out = & cargo build --locked --release --bin WOS-Launcher --target $target --target-dir (Join-Path $root 'target') 2>&1
            $code = $LASTEXITCODE
        } finally { Pop-Location }
        $binary = Join-Path $root "target/$target/release/WOS-Launcher.exe"
    }
    foreach ($line in $out) { Write-Host "    $line" }
    if ($code -ne 0) { throw "bootstrap build failed (exit $code)" }
    if ("$out" -match '(?m)warning:') { throw 'bootstrap build emitted warnings' }
    if ($Distro) {
        $builtCompiler = Get-Content -LiteralPath (Join-Path $root 'target/ftesurf-linux/compiler.txt')
        if (($builtCompiler -join "`n").Trim() -cne ($compiler -join "`n").Trim()) { throw 'Linux compiler changed during bootstrap build' }
    }
    $after = Get-BootstrapSource $root
    if ($after.commit -ne $Source.commit -or $after.source_sha256 -ne $Source.source_sha256) {
        throw 'bootstrap source changed during its build; refusing mixed provenance'
    }
    if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) { throw 'bootstrap build produced no executable' }
    [ordered]@{
        binary = $binary
        provenance = [ordered]@{
            commit = $Source.commit; source_sha256 = $Source.source_sha256
            dirty_source = $Source.dirty_source; rustc = "$toolchain".Trim(); target = $target
            sha256 = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
            builder = $(if ($Distro) { 'isolated Bullseye glibc 2.31; locked offline Cargo; baseline --help' } else { 'native Windows Cargo' })
            policy = 'separate archive bootstrap; never replaced by the ordinary update manifest'
        }
    }
}

# Linux host only. There is no MSVC toolchain here, so the Windows bootstrap is the previous release's standalone
# launcher, accepted ONLY when that release recorded this exact source -- commit and the full source fingerprint
# Get-BootstrapSource computes, clean -- for a Windows x86_64 target, and the file hashes to what it published.
# Nothing is rebuilt and nothing is taken from a player install: the bytes are a published, hash-pinned artifact
# of the same source. Any other source (a launcher change) needs a Windows host to rebuild it.
function Use-PublishedBootstrap ($Source, [string]$From) {
    if (-not $From) { throw 'a Linux host cannot build the Windows bootstrap: pass -ReuseWindowsBootstrap <dir> holding the previous release''s version.json and the WOS-Launcher-<version>.exe it names' }
    $From = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($From)
    $metaPath = Join-Path $From 'version.json'
    if (-not (Test-Path -LiteralPath $metaPath -PathType Leaf)) { throw "no version.json in $From" }
    $meta = [IO.File]::ReadAllText($metaPath) | ConvertFrom-Json -AsHashtable
    $b = $meta['bootstrap']
    if (-not $b) { throw "$metaPath records no bootstrap" }
    if ($b['commit'] -cne $Source.commit -or $b['source_sha256'] -cne $Source.source_sha256) {
        throw "published bootstrap ($($meta['version'])) was built from other source (commit $($b['commit'])); a launcher change must be rebuilt on a Windows host"
    }
    if (@($b['dirty_source']).Count -or $Source.dirty_source.Count) { throw 'published or current bootstrap source is dirty' }
    if ($b['target'] -cnotmatch '^x86_64-pc-windows-(msvc|gnu)$') { throw "published bootstrap target '$($b['target'])' is not Windows x86_64" }
    if ("$($b['sha256'])" -notmatch '^[0-9A-Fa-f]{64}$') { throw 'published bootstrap has no sha256' }
    $dl = @($meta['bootstrap_downloads'] | Where-Object { $_['platform'] -ceq 'win64' })
    if ($dl.Count -ne 1) { throw 'published metadata names no single win64 standalone bootstrap' }
    $name = [string]$dl[0]['name']
    if ($name -cnotmatch '^WOS-Launcher-\d+\.\d+\.\d+\.exe$') { throw "unexpected published bootstrap name '$name'" }
    $binary = Join-Path $From $name
    if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) { throw "missing $binary (fetch $($dl[0]['url']))" }
    if ((Get-Item -LiteralPath $binary).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'linked published bootstrap is not allowed' }
    $sha = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
    if ($sha -ine $b['sha256'] -or $sha -ine [string]$dl[0]['sha256']) { throw "$name does not hash to the published bootstrap ($($b['sha256']))" }
    $bytes = [IO.File]::ReadAllBytes($binary)
    $pe = if ($bytes.Length -gt 64) { [BitConverter]::ToInt32($bytes, 60) } else { -1 }
    if ($bytes.Length -lt 64 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A -or $pe -lt 64 -or $pe + 6 -gt $bytes.Length -or
        [BitConverter]::ToUInt32($bytes, $pe) -ne 0x00004550 -or [BitConverter]::ToUInt16($bytes, $pe + 4) -ne 0x8664) { throw "$name is not an x86-64 PE executable" }
    [ordered]@{
        binary = $binary
        provenance = [ordered]@{
            commit = $Source.commit; source_sha256 = $Source.source_sha256
            dirty_source = $Source.dirty_source; rustc = "$($b['rustc'])"; target = "$($b['target'])"
            sha256 = $sha
            builder = "published $($meta['version']) bootstrap reused, same source fingerprint ($($b['builder']))"
            policy = 'separate archive bootstrap; never replaced by the ordinary update manifest'
        }
    }
}

# The one Windows launcher that may enter a release without an Authenticode signature (Lex, 24 Dec 2026: 0.1.11 may go
# out unsigned while SignPath is not set up; the launcher it replaces, 8de1339's, is unsigned too). One exact file: the
# exe the launcher repo's CI built from this commit, as the download page has served it since 24 Dec. The signed feed
# still names its hash, so an install takes these bytes and no others. A later launcher needs a signature
# (Use-CIBootstrap) or its own decision here; the release after this one reuses the file (Use-PublishedBootstrap).
$script:UnsignedLauncherPin = [ordered]@{
    version = '0.1.11'; commit = '1d3c203d254112f13c742a25d8bf10a2a5f5b709'
    sha256 = 'b7d112cbf234a1010246cfb012cf2e328ae2f27d80d52f22ecad23f3765878f0'; size = 3932672
    url = 'https://dl.proto.bar/ftesurf/launcher/WOS-Launcher-0.1.11.exe'
    run = 'https://github.com/ProtoAus/Quakers-Launcher/actions/runs/51525805491'
    rustc = 'rustc 1.100.1 (20ddd0171 2026-11-25)'; target = 'x86_64-pc-windows-msvc'
}

function Use-UnsignedBootstrap ($Source, [string]$File, $Pin = $script:UnsignedLauncherPin) {
    if ($Source.dirty_source.Count) { throw 'the Windows launcher source is dirty' }
    if ($Source.commit -cne $Pin.commit) { throw "only launcher $($Pin.version) ($($Pin.commit)) may ship unsigned, not $($Source.commit)" }
    if (-not $File) { throw "no file given; fetch $($Pin.url)" }
    $File = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($File)
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "missing $File (fetch $($Pin.url))" }
    if ((Get-Item -LiteralPath $File).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'a linked launcher file is not allowed' }
    $sha = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash
    if ((Get-Item -LiteralPath $File).Length -ne $Pin.size -or $sha -ine $Pin.sha256) { throw "$File is not the approved launcher $($Pin.version) ($($Pin.sha256))" }
    [ordered]@{
        binary = $File
        provenance = [ordered]@{
            commit = $Source.commit; source_sha256 = $Source.source_sha256
            dirty_source = $Source.dirty_source; rustc = $Pin.rustc; target = $Pin.target
            sha256 = $sha
            builder = "GitHub Actions $($Pin.run); not code-signed (approved for launcher $($Pin.version) only)"
            policy = 'separate archive bootstrap; never replaced by the ordinary update manifest'
        }
    }
}

# P1913, Linux host: the Windows bootstrap from the launcher repo's CI (.github/workflows/windows.yml), signed through
# SignPath Foundation. Get-CIBootstrapRun saves GitHub's own record of the run and its artifact zips (gh, github.com);
# Use-CIBootstrap checks them offline: the run built THIS clean commit on main from a manual dispatch and succeeded (its
# sign job is Windows' own Authenticode check), every zip hashes to GitHub's digest, the exe's signature verifies, was
# made by the signer's certificate and covers this exe, and apart from it the exe is byte for byte the unsigned build.
$script:CIBootstrapRepo = 'ProtoAus/Quakers-Launcher'
$script:CIBootstrapFiles = [ordered]@{ 'WOS-Launcher-signed' = 'WOS-Launcher.exe'; 'WOS-Launcher-unsigned' = 'WOS-Launcher.exe'; 'provenance' = 'provenance.json' }

function Get-CIBootstrapRun ([string]$RunId, [string]$Dir, [string]$Repo = $script:CIBootstrapRepo) {
    if ($RunId -cnotmatch '^[0-9]{1,20}$') { throw "not a GitHub Actions run id: '$RunId'" }
    if (Test-Path -LiteralPath $Dir) { throw "$Dir exists; the CI bootstrap needs a new folder" }
    New-Item -ItemType Directory -Path $Dir -Force | Out-Null
    # gh writes the response body to stdout; the shell redirect keeps a zip's bytes.
    $save = { param($path, $file)
        $r = Invoke-NativeRaw @('sh', '-c', 'gh api --hostname github.com -H "Accept: application/vnd.github+json" "$1" > "$2"', 'gh-api', $path, $file)
        if ($r.Rc -ne 0) { throw "gh api $path failed: $($r.Lines -join ' ')" } }
    & $save "repos/$Repo/actions/runs/$RunId" (Join-Path $Dir 'run.json')
    & $save "repos/$Repo/actions/runs/$RunId/artifacts?per_page=100" (Join-Path $Dir 'artifacts.json')
    $arts = @(([IO.File]::ReadAllText((Join-Path $Dir 'artifacts.json')) | ConvertFrom-Json -AsHashtable)['artifacts'])
    foreach ($name in $script:CIBootstrapFiles.Keys) {
        $a = @($arts | Where-Object { $_['name'] -ceq $name })
        if ($a.Count -ne 1) { throw "run $RunId has $($a.Count) artifacts named $name (a signed build needs a manual run with sign)" }
        & $save "repos/$Repo/actions/artifacts/$($a[0]['id'])/zip" (Join-Path $Dir "$name.zip")
    }
    return $Dir
}

function Get-PECertificateTable ([byte[]]$Bytes) {
    $pe = if ($Bytes.Length -gt 64) { [BitConverter]::ToInt32($Bytes, 60) } else { -1 }
    if ($Bytes.Length -lt 64 -or $Bytes[0] -ne 0x4D -or $Bytes[1] -ne 0x5A -or $pe -lt 64 -or $pe + 176 -gt $Bytes.Length -or
        [BitConverter]::ToUInt32($Bytes, $pe) -ne 0x00004550 -or [BitConverter]::ToUInt16($Bytes, $pe + 4) -ne 0x8664 -or
        [BitConverter]::ToUInt16($Bytes, $pe + 24) -ne 0x20B) { throw 'not an x86-64 PE32+ executable' }
    if ([BitConverter]::ToUInt32($Bytes, $pe + 24 + 108) -lt 5) { throw 'the PE header has no security directory slot' }
    $at = $pe + 24 + 112 + 4 * 8    # IMAGE_DIRECTORY_ENTRY_SECURITY; its offset is a file offset
    [ordered]@{ Checksum = $pe + 24 + 64; Entry = $at; Offset = [BitConverter]::ToUInt32($Bytes, $at); Size = [BitConverter]::ToUInt32($Bytes, $at + 4) }
}

# The exe's Authenticode signature, checked offline. openssl's PKCS#7 verifier (smime: cms cannot parse Authenticode)
# checks the SignerInfo signature and writes the certificate that made it; that certificate must be a code-signing
# certificate chained, through the signature's own certificates, to a PINNED root (no time check: the signature's
# timestamp outlives the certificate), since smime -noverify leaves its name unauthenticated. The content must be
# Authenticode's (SpcIndirectDataContent of SpcPeImageData) and end with this file's SHA-256 Authenticode hash (all
# bytes before the certificate table, leaving out the checksum and the security entry). Returns the signer's and its
# issuer's commonNames.
function Get-CodeSignRoots {
    # Only roots taken from the CA itself; never the system TLS bundle (a locally added root would widen it).
    $pinned = Join-Path $PSScriptRoot 'codesign-roots.pem'
    if (Test-Path -LiteralPath $pinned -PathType Leaf) { return @($pinned) }
    return @()
}

# The eContentType of a DER PKCS#7 SignedData: ContentInfo { OID, [0] { SignedData { version, digestAlgorithms, { OID ...
function Get-PKCS7ContentType ([byte[]]$Der) {
    $pos = 0
    $tl = { param($want, [switch]$Enter)
        if ($script:p7pos + 2 -gt $Der.Length -or $Der[$script:p7pos] -ne $want) { throw 'the signature is not PKCS#7 SignedData' }
        $n = [int]$Der[$script:p7pos + 1]; $h = 2
        if ($n -band 0x80) { $k = $n -band 0x7F; if ($k -lt 1 -or $k -gt 3) { throw 'the signature is not PKCS#7 SignedData' }
            $n = 0; for ($i = 0; $i -lt $k; $i++) { $n = $n * 256 + $Der[$script:p7pos + 2 + $i] }; $h += $k }
        $start = $script:p7pos + $h
        if ($start + $n -gt $Der.Length) { throw 'the signature is not PKCS#7 SignedData' }
        $script:p7pos = if ($Enter) { $start } else { $start + $n }
        return [Convert]::ToHexString($Der, $start, $n) }
    $script:p7pos = 0
    & $tl 0x30 -Enter | Out-Null
    if ((& $tl 0x06) -cne '2A864886F70D010702') { throw 'the signature is not PKCS#7 SignedData' }
    & $tl 0xA0 -Enter | Out-Null; & $tl 0x30 -Enter | Out-Null; & $tl 0x02 | Out-Null; & $tl 0x31 | Out-Null; & $tl 0x30 -Enter | Out-Null
    return (& $tl 0x06)
}

function Get-PEAuthenticodeSigner ([byte[]]$Bytes, [string[]]$Roots = (Get-CodeSignRoots)) {
    $t = Get-PECertificateTable $Bytes
    if (-not $t.Size) { throw 'the exe carries no signature' }
    if ($t.Offset + $t.Size -gt $Bytes.Length -or $t.Size -lt 16) { throw 'the signature table runs past the file' }
    $len = [BitConverter]::ToUInt32($Bytes, $t.Offset)
    if ($len -lt 16 -or $len -gt $t.Size -or [BitConverter]::ToUInt16($Bytes, $t.Offset + 4) -ne 0x0200 -or
        [BitConverter]::ToUInt16($Bytes, $t.Offset + 6) -ne 0x0002) { throw 'the signature is not a PKCS#7 WIN_CERTIFICATE' }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('wossig-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $sig = [byte[]]::new($len - 8); [Array]::Copy($Bytes, $t.Offset + 8, $sig, 0, $len - 8)
        $der = Join-Path $tmp 'sig.p7'; $pem = Join-Path $tmp 'signer.pem'; $content = Join-Path $tmp 'content.bin'
        [IO.File]::WriteAllBytes($der, $sig)
        if ((Get-PKCS7ContentType $sig) -cne '2B060104018237020104') { throw 'the signature is not Authenticode (content type)' }
        $r = Invoke-NativeRaw @('openssl', 'smime', '-verify', '-inform', 'DER', '-in', $der, '-noverify', '-binary', '-signer', $pem, '-out', $content)
        if ($r.Rc -ne 0) { throw "the signature does not verify: $($r.Lines -join ' ')" }
        if ([regex]::Matches([IO.File]::ReadAllText($pem), '-----BEGIN CERTIFICATE-----').Count -ne 1) { throw 'the signature must have exactly one signer' }
        $Roots = @($Roots | Where-Object { $_ })   # an empty list arrives as `$null
        if (-not $Roots.Count) { throw 'no code-signing root is pinned: add the signer CA''s root to src/release/codesign-roots.pem, taken from the CA itself' }
        $bag = Join-Path $tmp 'bag.pem'; $trust = Join-Path $tmp 'roots.pem'
        $r = Invoke-NativeRaw @('openssl', 'pkcs7', '-inform', 'DER', '-in', $der, '-print_certs', '-out', $bag)
        if ($r.Rc -ne 0) { throw "openssl cannot list the signature's certificates: $($r.Lines -join ' ')" }
        [IO.File]::WriteAllText($trust, (($Roots | ForEach-Object { [IO.File]::ReadAllText($_) }) -join "`n"))
        $r = Invoke-NativeRaw @('openssl', 'verify', '-no_check_time', '-purpose', 'codesign', '-no-CApath', '-no-CAstore', '-CAfile', $trust, '-untrusted', $bag, $pem)
        if ($r.Rc -ne 0) { throw "the signer's certificate is not a code-signing certificate chained to a pinned root (src/release/codesign-roots.pem): $($r.Lines -join ' ')" }
        $ih = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
        $ih.AppendData($Bytes, 0, $t.Checksum); $ih.AppendData($Bytes, $t.Checksum + 4, $t.Entry - $t.Checksum - 4)
        $ih.AppendData($Bytes, $t.Entry + 8, $t.Offset - $t.Entry - 8); $h = $ih.GetHashAndReset()
        $c = [Convert]::ToHexString([IO.File]::ReadAllBytes($content))
        # smime writes SpcIndirectDataContent's value: SpcAttributeTypeAndOptionalValue (SpcPeImageData), then DigestInfo.
        if ($c -cnotmatch '^30[0-7][0-9A-F]060A2B06010401823702010F') { throw 'the signature is not Authenticode (not a PE image digest)' }
        if ($c -cnotmatch ('0609608648016503040201(0500)?0420' + [Convert]::ToHexString($h) + '$')) { throw 'the signature was made for another file' }
        # One attribute per line; esc_ctrl and esc_2253 keep a value from faking another attribute or line.
        $n = Invoke-NativeRaw @('openssl', 'x509', '-in', $pem, '-noout', '-subject', '-issuer', '-nameopt', 'esc_ctrl,esc_2253,utf8,sep_multiline,space_eq,lname')
        if ($n.Rc -ne 0) { throw "openssl cannot read the signer certificate: $($n.Lines -join ' ')" }
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    $out = [ordered]@{ Subject = [Collections.Generic.List[string]]::new(); Issuer = [Collections.Generic.List[string]]::new() }
    $part = $null
    foreach ($line in $n.Lines) {
        if ($line -ceq 'subject=') { $part = 'Subject' } elseif ($line -ceq 'issuer=') { $part = 'Issuer' }
        elseif ($part -and $line -cmatch '^\s+commonName = (.*)$') { $out[$part].Add($Matches[1]) }
    }
    return $out
}

# True when $Signed is $Unsigned plus an Authenticode signature: the same bytes except the PE checksum and the
# security directory entry, zero padding to 8 bytes, then the certificate table to the end of the file.
function Test-PESignedFrom ([byte[]]$Signed, [byte[]]$Unsigned) {
    $s = Get-PECertificateTable $Signed; $u = Get-PECertificateTable $Unsigned
    if ($u.Size -or -not $s.Size -or $s.Checksum -ne $u.Checksum) { return $false }
    if ($s.Offset -lt $Unsigned.Length -or $s.Offset - $Unsigned.Length -ge 8 -or $s.Offset + $s.Size -ne $Signed.Length) { return $false }
    for ($i = $Unsigned.Length; $i -lt $s.Offset; $i++) { if ($Signed[$i]) { return $false } }
    $a = [byte[]]::new($Unsigned.Length); [Array]::Copy($Signed, $a, $Unsigned.Length); $b = [byte[]]$Unsigned.Clone()
    foreach ($x in @($a, $b)) { [Array]::Clear($x, $s.Checksum, 4); [Array]::Clear($x, $s.Entry, 8) }
    $h = [Security.Cryptography.SHA256]
    return [Convert]::ToHexString($h::HashData($a)) -ceq [Convert]::ToHexString($h::HashData($b))
}

function Use-CIBootstrap ($Source, [string]$Dir, [string]$Signer = 'SignPath Foundation', [string]$Repo = $script:CIBootstrapRepo, [string[]]$Roots = (Get-CodeSignRoots)) {
    if ($Source.dirty_source.Count) { throw 'the Windows launcher source is dirty' }
    $run = [IO.File]::ReadAllText((Join-Path $Dir 'run.json')) | ConvertFrom-Json -AsHashtable
    $id = "$($run['id'])"
    if ("$($run['head_sha'])" -cne $Source.commit) { throw "CI run $id built $($run['head_sha']), not the Windows launcher source $($Source.commit)" }
    if ("$($run['path'])" -cne '.github/workflows/windows.yml') { throw "CI run $id is not the windows workflow ($($run['path']))" }
    if ("$($run['repository']['full_name'])" -cne $Repo -or "$($run['head_repository']['full_name'])" -cne $Repo) { throw "CI run $id is not a run of $Repo's own code" }
    if ("$($run['head_branch'])" -cne 'main') { throw "CI run $id is not on main ($($run['head_branch']))" }
    if ("$($run['event'])" -cne 'workflow_dispatch') { throw "CI run $id is not a manual run ($($run['event']))" }
    if ("$($run['status'])" -cne 'completed') { throw "CI run $id has not finished ($($run['status']))" }
    if ("$($run['conclusion'])" -cne 'success') { throw "CI run $id did not succeed ($($run['conclusion']))" }
    $arts = @(([IO.File]::ReadAllText((Join-Path $Dir 'artifacts.json')) | ConvertFrom-Json -AsHashtable)['artifacts'])
    $files = @{}
    foreach ($name in $script:CIBootstrapFiles.Keys) {
        $a = @($arts | Where-Object { $_['name'] -ceq $name })
        if ($a.Count -ne 1) { throw "CI run $id has $($a.Count) artifacts named $name" }
        if ("$($a[0]['workflow_run']['id'])" -cne $id -or "$($a[0]['workflow_run']['head_sha'])" -cne $Source.commit) { throw "artifact $name is not from run $id" }
        $zip = Join-Path $Dir "$name.zip"
        $digest = 'sha256:' + (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
        if ($digest -cne "$($a[0]['digest'])") { throw "$name.zip does not hash to GitHub's digest $($a[0]['digest'])" }
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $want = $script:CIBootstrapFiles[$name]
            if ($z.Entries.Count -ne 1 -or $z.Entries[0].FullName -cne $want) { throw "$name.zip must hold exactly $want" }
            $ms = [IO.MemoryStream]::new(); $st = $z.Entries[0].Open(); try { $st.CopyTo($ms) } finally { $st.Dispose() }
            $files[$name] = $ms.ToArray()
        } finally { $z.Dispose() }
    }
    $prov = [Text.Encoding]::UTF8.GetString($files['provenance']) | ConvertFrom-Json -AsHashtable
    $unsignedSha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($files['WOS-Launcher-unsigned'])).ToLower()
    if ("$($prov['commit'])" -cne $Source.commit) { throw 'provenance.json names another commit' }
    if ("$($prov['run_id'])" -cne $id) { throw 'provenance.json names another run' }
    if ("$($prov['unsigned_sha256'])" -cne $unsignedSha) { throw 'provenance.json does not describe the unsigned exe' }
    if ("$($prov['target'])" -cnotmatch '^x86_64-pc-windows-(msvc|gnu)$') { throw "CI target '$($prov['target'])' is not Windows x86_64" }
    $sig = Get-PEAuthenticodeSigner $files['WOS-Launcher-signed'] $Roots
    if ($sig.Subject.Count -ne 1 -or $sig.Subject[0] -cne $Signer) { throw "the exe is signed by '$($sig.Subject -join "', '")', not $Signer" }
    if (-not (Test-PESignedFrom $files['WOS-Launcher-signed'] $files['WOS-Launcher-unsigned'])) { throw 'the signed exe differs from the run''s unsigned build beyond its signature' }
    $binary = Join-Path $Dir 'WOS-Launcher.exe'
    [IO.File]::WriteAllBytes($binary, $files['WOS-Launcher-signed'])
    [ordered]@{
        binary = $binary
        provenance = [ordered]@{
            commit = $Source.commit; source_sha256 = $Source.source_sha256
            dirty_source = $Source.dirty_source; rustc = "$($prov['rustc'])"; target = "$($prov['target'])"
            sha256 = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
            builder = "GitHub Actions $Repo run $id ($($run['html_url'])); Authenticode-signed by $Signer (issuer $($sig.Issuer -join ', '))"
            policy = 'separate archive bootstrap; never replaced by the ordinary update manifest'
        }
    }
}
