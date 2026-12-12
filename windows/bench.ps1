# Measures a running OpenAI-compatible server the same way whatever the engine
# (llama.cpp, Betelgeuse, Strata or another), so engines and machines can be
# compared; mac/bench.py does the same on a Mac, so rows from both fit one table:
#   prose, code  decode speed of a 300-token answer, and time to first token
#   long         prefill speed of an 8K-token prompt (what coding agents wait on)
# Every request starts with a unique id, so a prompt cache cannot help.
# Tokens count the same with thinking on or off; thinking is turned off by
# default, as in the Mac measurements.
#   .\bench.ps1                                   the server on port 8080
#   .\bench.ps1 -Url http://127.0.0.1:8081/v1     another port
#   .\bench.ps1 -Label strata -Csv results.csv    also append the medians to a CSV
#   .\bench.ps1 -Tests prose,code -Runs 5         fewer tests, more runs
#   .\bench.ps1 -Extra '{"reasoning_effort":"none"}'   fields an engine needs
#   .\bench.ps1 -Temperature 0                   greedy, as engines' own benchmarks
#                                                 often are (drafts guess it best)
param(
    [string]$Url = "http://127.0.0.1:8080/v1",
    [string]$Model = "",
    [string[]]$Tests = @("prose", "code", "long"),
    [int]$Runs = 3,
    [int]$Tokens = 300,
    [int]$LongLines = 400,
    [double]$Temperature = 0.7,
    [switch]$Thinking,
    [string]$Extra = "",
    [string]$Label = "",
    [string]$Csv = ""
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Net.Http
$Url = $Url.TrimEnd("/")
$client = New-Object System.Net.Http.HttpClient
$client.Timeout = [TimeSpan]::FromMinutes(30)

if (-not $Model) { $Model = (Invoke-RestMethod "$Url/models").data[0].id }

$prompts = @{
    prose = "Write a long story, at least 800 words, about a lighthouse keeper who finds a message in a bottle. Plain paragraphs, no title."
    code  = "Write a complete Python module, at least 200 lines, with an LRU cache class (get, put, delete, resize, stats), type hints, docstrings and unittest tests. Code only."
}
$lines = foreach ($i in 1..$LongLines) {
    "Item {0:d4}: the delivery to warehouse {1} left at {2:d2}:{3:d2} carrying {4} boxes of parts." -f $i, ($i % 17), ($i % 24), ($i * 7 % 60), ($i * 13 % 90)
}
$prompts.long = ($lines -join "`n") + "`n`nWhich warehouse did item 0007 go to? Answer with the number only."

function Get-Median([double[]]$xs) {
    $s = @($xs | Sort-Object)
    if ($s.Count % 2) { $s[[int][math]::Floor($s.Count / 2)] } else { ($s[$s.Count / 2 - 1] + $s[$s.Count / 2]) / 2 }
}

# Streams one answer and times it on this side: the first token and the rest.
function Invoke-Bench([string]$Prompt, [int]$Max) {
    $body = @{
        model          = $Model
        messages       = @(@{ role = "user"; content = "Request $([guid]::NewGuid()).`n$Prompt" })
        max_tokens     = $Max
        temperature    = $Temperature
        top_p          = 0.8
        stream         = $true
        stream_options = @{ include_usage = $true }
    }
    # The Qwen4 template in llama.cpp needs both keys to turn thinking off.
    if (-not $Thinking) { $body.chat_template_kwargs = @{ enable_thinking = $false; reasoning_effort = "off" } }
    if ($Extra) { ($Extra | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $body[$_.Name] = $_.Value } }
    $json = ConvertTo-Json -InputObject $body -Depth 10 -Compress

    $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, "$Url/chat/completions")
    $req.Content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, "application/json")
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $resp = $client.SendAsync($req, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
    if (-not $resp.IsSuccessStatusCode) {
        throw "HTTP $([int]$resp.StatusCode): $($resp.Content.ReadAsStringAsync().GetAwaiter().GetResult())"
    }
    $reader = New-Object System.IO.StreamReader($resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
    $first = $null; $chunks = 0; $thought = 0; $usage = $null; $timings = $null
    while ($null -ne ($line = $reader.ReadLine())) {
        if (-not $line.StartsWith("data:")) { continue }
        $data = $line.Substring(5).Trim()
        if ($data -eq "[DONE]") { break }
        $obj = $data | ConvertFrom-Json
        if ($obj.usage) { $usage = $obj.usage }
        if ($obj.timings) { $timings = $obj.timings }
        foreach ($c in @($obj.choices)) {
            $r = "$($c.delta.reasoning_content)$($c.delta.reasoning)"
            if ($r -or $c.delta.content) {
                if ($null -eq $first) { $first = $sw.Elapsed.TotalSeconds }
                $chunks++
                if ($r) { $thought++ }
            }
        }
    }
    $end = $sw.Elapsed.TotalSeconds
    $reader.Dispose(); $resp.Dispose()
    if ($null -eq $first) { throw "The server sent no tokens." }

    # Without usage in the stream, one chunk is counted as one token.
    $n = if ($usage -and $usage.completion_tokens) { [int]$usage.completion_tokens } else { $chunks }
    [pscustomobject]@{
        PromptTokens = if ($usage) { [int]$usage.prompt_tokens } else { 0 }
        Tokens       = $n
        Counted      = [bool]($usage -and $usage.completion_tokens)
        Thought      = $thought
        Ttft         = $first
        Decode       = if ($n -gt 1 -and $end -gt $first) { ($n - 1) / ($end - $first) } else { 0 }
        Server       = if ($timings -and $timings.predicted_per_second) { [double]$timings.predicted_per_second } else { 0 }
    }
}

# The GPU and the RAM, so CSV rows from different machines can be told apart.
$machine = try {
    $gpu = (nvidia-smi --query-gpu=name --format=csv,noheader | Select-Object -First 1).Trim()
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    "$gpu, $ram GB"
} catch { [Environment]::MachineName }

Write-Host "Model $Model at $Url, temperature $Temperature, $Runs runs per test after one warm-up"
Write-Host $machine
$null = Invoke-Bench $prompts.prose 32
$rows = foreach ($t in $Tests) {
    if (-not $prompts.ContainsKey($t)) { throw "Tests must be prose, code or long." }
    $max = if ($t -eq "long") { 16 } else { $Tokens }
    $rs = foreach ($i in 1..$Runs) {
        $r = Invoke-Bench $prompts[$t] $max
        if ($t -eq "long") {
            Write-Host ("  {0} {1}: {2} prompt tokens, first token {3:n2} s" -f $t, $i, $r.PromptTokens, $r.Ttft)
        } else {
            Write-Host ("  {0} {1}: {2} tokens, first token {3:n2} s, {4:n1} tok/s" -f $t, $i, $r.Tokens, $r.Ttft, $r.Decode)
        }
        $r
    }
    $decode = @($rs | ForEach-Object { $_.Decode })
    $server = @($rs | Where-Object { $_.Server -gt 0 } | ForEach-Object { $_.Server })
    $prefill = @($rs | Where-Object { $_.PromptTokens -gt 0 } | ForEach-Object { $_.PromptTokens / $_.Ttft })
    [pscustomobject]@{
        Label          = $Label
        Machine        = $machine
        Temperature    = $Temperature
        Test           = $t
        Runs           = $Runs
        PromptTokens   = [int](Get-Median @($rs | ForEach-Object { $_.PromptTokens }))
        Tokens         = [int](Get-Median @($rs | ForEach-Object { $_.Tokens }))
        TtftS          = [math]::Round((Get-Median @($rs | ForEach-Object { $_.Ttft })), 2)
        DecodeTokS     = if ($t -eq "long") { "" } else { [math]::Round((Get-Median $decode), 1) }
        DecodeRange    = if ($t -eq "long") { "" } else { "{0:n1}-{1:n1}" -f ($decode | Measure-Object -Minimum).Minimum, ($decode | Measure-Object -Maximum).Maximum }
        PrefillTokS    = if ($t -eq "long" -and $prefill.Count) { [math]::Round((Get-Median $prefill), 0) } else { "" }
        ServerTokS     = if ($t -ne "long" -and $server.Count) { [math]::Round((Get-Median $server), 1) } else { "" }
        ThinkingChunks = [int](Get-Median @($rs | ForEach-Object { $_.Thought }))
        Counted        = if (@($rs | Where-Object { -not $_.Counted }).Count) { "chunks" } else { "usage" }
    }
}
$rows | Format-Table -AutoSize Test, PromptTokens, Tokens, TtftS, DecodeTokS, DecodeRange, PrefillTokS, ServerTokS, ThinkingChunks, Counted |
    Out-String -Width 200 | Write-Host
if ($rows | Where-Object { $_.Counted -eq "chunks" }) {
    Write-Warning "The server sent no token count, so stream chunks were counted as tokens; an engine that sends several tokens per chunk reads slower than it is."
}
if ($rows | Where-Object { $_.ThinkingChunks -gt 0 }) {
    Write-Warning "The model thought before answering; the speeds still count every token, but -Extra may be needed to turn thinking off on this engine."
}
if ($Csv) { $rows | Export-Csv -Path $Csv -Append -NoTypeInformation }
