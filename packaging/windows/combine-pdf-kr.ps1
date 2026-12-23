# PDF크래프트 한국어판: 탐색기 '보내기 > PDF 하나로 합치기'
# 고른 PDF를 파일 이름 순서(숫자는 크기대로)로 합쳐 첫 파일과 같은 폴더에 저장한다.
Add-Type -AssemblyName System.Windows.Forms
$title = 'PDF 하나로 합치기'
$files = @($args | Where-Object { $_ -and ($_ -match '\.pdf$') -and (Test-Path -LiteralPath $_) })
if ($files.Count -lt 2) {
  [System.Windows.Forms.MessageBox]::Show('PDF 파일을 2개 이상 골라 주세요.', $title) | Out-Null
  exit 1
}
$sorted = @($files | Sort-Object { [regex]::Replace([System.IO.Path]::GetFileName($_), '\d+', { $args[0].Value.PadLeft(20, '0') }) })
$dir = Split-Path -Parent $sorted[0]
$out = Join-Path $dir ('합친 PDF_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.pdf')
$cli = Join-Path $PSScriptRoot 'pdfcraft-cli.exe'
if (-not (Test-Path -LiteralPath $cli)) {
  [System.Windows.Forms.MessageBox]::Show('pdfcraft-cli.exe를 찾지 못했어요. PDF크래프트를 다시 설치해 주세요.', $title) | Out-Null
  exit 1
}
$err = & $cli combine @sorted --out $out 2>&1 | Out-String
if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $out)) {
  Start-Process explorer.exe -ArgumentList "/select,`"$out`""
} else {
  [System.Windows.Forms.MessageBox]::Show("합치지 못했어요.`n`n$err", $title) | Out-Null
  exit 1
}
