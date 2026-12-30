# 이팜 약품유효기간리스트 저장 (재고관리 > 약품유효기간조회 > 시작일자 2024-01-01 · 유효기간없는 사입내역 포함 · 재고 0제외 > 조회 > 미리보기 출력 > 변환 XLSX)
# 사용: powershell -NoProfile -File ipam_exp.ps1 -OutPath "C:\...\약품유효기간리스트261230.xlsx" [-LogPath 로그.txt]
# PC 약국비서의 자동 가져오기가 일주일에 한 번 부름 (main.js). 실패하면 로그 마지막 줄이 "... 실패: 이유". 위치는 2026-12-30 1920x1080 최대화 화면에서 잰 값.
# 이 화면은 조회·출력만 씀. 자료를 바꾸는 단추는 누르지 않음.
param([Parameter(Mandatory=$true)][string]$OutPath,[string]$LogPath='')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms, System.IO.Compression.FileSystem
Add-Type @"
using System; using System.Runtime.InteropServices;
public class EW {
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(int f,int x,int y,int d,int e);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int c);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern void keybd_event(byte k,byte s,int f,int e);
}
"@
[void][EW]::SetProcessDPIAware()
$A = [System.Windows.Automation.AutomationElement]
$Scope = [System.Windows.Automation.TreeScope]
$root = $A::RootElement
$log = if ($LogPath) { $LogPath } else { Join-Path $PSScriptRoot '유효기간저장_로그.txt' }

function Log($msg) { $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $msg; Add-Content -Path $log -Value $line -Encoding UTF8; Write-Output $line }

# 엉뚱한 질문 창(초기화 등)이 뜨면 아니오 누르고 멈춤 (다른 창 때문에 잘못 눌렸을 수 있어 처음부터 한 번 더 해 봄)
function NoSurprise($m) {
  foreach ($n in '초기화 하시겠습니까 ?','다른 이름으로 저장 확인') {
    $d = ByName $m $n
    if ($d) { foreach ($b in '아니오(N)','아니요(N)') { $no = ByName $m $b; if ($no) { $r = $no.Current.BoundingRectangle; RawClick ($r.X + $r.Width/2) ($r.Y + $r.Height/2); break } }; Retry "예상 못 한 질문 창 '$n' → 아니오 누르고 멈춤" }
  }
}
function Rect($el) { $el.Current.BoundingRectangle }
function ByName($parent, $name) { $parent.FindFirst($Scope::Descendants, (New-Object System.Windows.Automation.PropertyCondition($A::NameProperty, $name))) }
function ByNameType($parent, $name, $type) {
  $c = New-Object System.Windows.Automation.AndCondition((New-Object System.Windows.Automation.PropertyCondition($A::NameProperty, $name)), (New-Object System.Windows.Automation.PropertyCondition($A::ControlTypeProperty, $type)))
  $parent.FindFirst($Scope::Descendants, $c)
}
function ById($parent, $id) { $parent.FindFirst($Scope::Descendants, (New-Object System.Windows.Automation.PropertyCondition($A::AutomationIdProperty, $id))) }
function Need($el, $what) { if (-not $el) { Fail "$what 못 찾음" }; $el }
# 체크칸 켜짐 여부: 칸 가운데 11x11 안의 진한 점 수 (켜짐 약 7, 꺼짐 0)
function IsChecked($x, $y) {
  $bmp = New-Object System.Drawing.Bitmap 11,11; $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen([int]$x-5, [int]$y-5, 0, 0, $bmp.Size); $n = 0
  for ($i=0; $i -lt 11; $i++) { for ($j=0; $j -lt 11; $j++) { $c = $bmp.GetPixel($i,$j); if (($c.R+$c.G+$c.B)/3 -lt 110) { $n++ } } }
  $g.Dispose(); $bmp.Dispose(); $n -ge 3
}
function SetCheck($x, $y, $want, $what) {
  ClearWay $x $y
  if ((IsChecked $x $y) -ne $want) { Click $x $y; Start-Sleep -Milliseconds 400 }
  if ((IsChecked $x $y) -ne $want) { Retry "$what 체크 상태를 못 맞춤" }
}
function TopWins { $root.FindAll($Scope::Children, [System.Windows.Automation.Condition]::TrueCondition) }
function MainWin { foreach ($w in TopWins) { try { if ($w.Current.Name -like '이팜 (Ver*') { return $w } } catch {} } }
# xlsx 첫 시트에서 제목·검색기간·머리줄·자료 줄 수만 읽음 (자료 내용은 안 읽음)
function CheckXlsx($path) {
  $z = [System.IO.Compression.ZipFile]::OpenRead($path)
  try {
    $rd = { param($n) $en = $z.GetEntry($n); if (-not $en) { return $null }; $s = New-Object System.IO.StreamReader($en.Open(), [Text.Encoding]::UTF8); try { [xml]$s.ReadToEnd() } finally { $s.Close() } }
    $ssx = & $rd 'xl/sharedStrings.xml'
    $ss = @(); if ($ssx) { foreach ($si in $ssx.sst.si) { $ss += ($si.SelectNodes('.//*[local-name()="t"]') | ForEach-Object { $_.InnerText }) -join '' } }
    $sheet = $z.Entries | Where-Object { $_.FullName -like 'xl/worksheets/sheet*.xml' } | Select-Object -First 1
    if (-not $sheet) { return $null }
    $sx = & $rd $sheet.FullName
    $rows = @(); foreach ($r in $sx.worksheet.sheetData.row) {
      $vals = @(); foreach ($c in @($r.c)) { if ($c -and $c.v) { if ($c.t -eq 's') { $vals += $ss[[int]$c.v] } else { $vals += [string]$c.v } } }
      $rows += ,$vals
    }
    $hi = -1; for ($i = 0; $i -lt [Math]::Min(10, $rows.Count); $i++) { if ($rows[$i].Count -ge 4) { $hi = $i; break } }
    if ($hi -lt 0) { return $null }
    $data = 0; for ($i = $hi + 1; $i -lt $rows.Count; $i++) { if ($rows[$i].Count -ge 3) { $data++ } }
    [pscustomobject]@{ Top = (($rows[0..($hi-1)] | ForEach-Object { $_ -join ' ' }) -join ' '); Header = @($rows[$hi] | ForEach-Object { $_ -replace '\s','' }); Rows = $data }
  } finally { $z.Dispose() }
}
# 알림창 닫기·가린 창 기다리기·Front·Click·ClickEl·WaitFor·Fail·Retry·Cleanup
. (Join-Path $PSScriptRoot 'ipam_guard.ps1')

Log "시작 OutPath=$OutPath"
$outDir = Split-Path $OutPath -Parent
if (-not (Test-Path $outDir)) { Fail "저장 폴더 없음: $outDir" }

# 1. 이팜 본창 최대화·앞으로
$m = MainWin; if (-not $m) { Fail '이팜 본창 (이팜 (Ver...)) 없음' }
$h = [IntPtr]$m.Current.NativeWindowHandle
[void][EW]::ShowWindow($h, 3); [void][EW]::SetForegroundWindow($h); Start-Sleep -Milliseconds 800
# 이팜이 띄우는 '식약청 위해의약품 알림' 큰 창(안내만 함)이 앞에 있으면 '창닫기'로 닫음
foreach ($w in TopWins) { try { if ($w.Current.Name -like '*위해의약품 알림*') { $cb = ByName $w '창닫기'; if ($cb) { ClickCenter $cb; Log '위해의약품 알림 창 닫음'; Start-Sleep -Milliseconds 800 } } } catch {} }
Front
$left = LeftOpen; if ($left) { Log "시작 전에 '$left' 창이 열려 있어 닫음"; Cleanup; Start-Sleep -Seconds 1 }
$left = LeftOpen; if ($left) { Fail "시작 전에 이미 '$left' 창이 열려 있음 (이팜에서 닫고 다시 눌러 주세요)" }
[void](Popups)

# 2. 약품유효기간조회 화면 (열려 있으면 그 탭, 없으면 재고관리 메뉴 8번째 항목 = 재고현황및재고수정보다 두 칸 아래)
function Form { $f = ByNameType $m '약품유효기간조회' ([System.Windows.Automation.ControlType]::Window); if ($f -and (Rect $f).X -ge 0) { $f } }
$form = Form
if (-not $form) {
  Click 284 29   # 맨 위 메뉴 '재고관리'
  $pop = WaitFor { foreach ($w in TopWins) { try { if ($w.Current.ClassName -like 'WindowsForms10.Window.20808*') { return $w } } catch {} } } 3 '재고관리 메뉴'
  $pr = Rect $pop
  Click ($pr.X + 105) ($pr.Y + 181)   # 8번째 항목 '약품유효기간조회' (항목 간격 약 24, 6번째 = +133)
  $form = WaitFor { Form } 15 '약품유효기간조회 화면'
  Start-Sleep -Seconds 1
}
$fr = Rect $form
Log '약품유효기간조회 화면 찾음'

# 3. 시작일자 = 2024-01-01 고정 (약국 개업 2024, Dw 2026-12-30). 칸 위치: 폼 왼쪽 위에서 (117,52) 쯤 (2026-12-30 1920x1080 최대화: 폼 (3,75), 칸 (120,127,112x14), 시작일자 체크 (33,124))
$want = '2024-01-01'
SetCheck ($fr.X + 37) ($fr.Y + 58) $true '시작일자'   # 체크 네모 가운데 (2026-12-30 확인: 화면 (40,133)). 날짜 칸은 이 체크가 켜져야 나타남
Start-Sleep -Milliseconds 500
for ($try = 1; $try -le 3 -and -not (ByName $form $want); $try++) {
  Click ($fr.X + 135) ($fr.Y + 59); Start-Sleep -Milliseconds 300
  [System.Windows.Forms.SendKeys]::SendWait('{HOME}'); Start-Sleep -Milliseconds 100
  [System.Windows.Forms.SendKeys]::SendWait('^a'); Start-Sleep -Milliseconds 100
  [System.Windows.Forms.SendKeys]::SendWait('20240101'); Start-Sleep -Milliseconds 300
  [System.Windows.Forms.SendKeys]::SendWait('{TAB}'); Start-Sleep -Milliseconds 600
  if (-not (ByName $form $want)) { Log "시작일자가 안 바뀌어 다시 ($try)"; [void](Popups); Front }
}
if (-not (ByName $form $want)) { Retry "시작일자가 $want 로 안 바뀜" }
Log "시작일자 $want"

# 4. 유효기간 칸 끔 · 유효기간없는 사입내역 포함 켬 · 재고 0제외 켬
# 이 체크칸들은 이름이 안 읽혀서 폼 왼쪽 위 기준 고정 위치(네모 가운데)로 누름 (2026-12-30 확인)
SetCheck ($fr.X + 37) ($fr.Y + 109) $false '유효기간 (기간 거르기)'
SetCheck ($fr.X + 387) ($fr.Y + 109) $true '유효기간없는 사입내역 포함'
SetCheck ($fr.X + 622) ($fr.Y + 109) $true '재고 0제외'
Log '체크칸 맞춤'

# 5. 조회 → 결과가 다 나올 때까지 (표 내용은 못 읽음: 출력 단추가 다시 눌릴 수 있게 될 때까지 + 넉넉히)
ClickEl (Need (ByName $form '조회') '조회 단추')
Start-Sleep -Seconds 3
$t = (Get-Date).AddSeconds(90)
while ((Get-Date) -lt $t) { [void](Popups); $o = ByName $form '출력'; if ($o -and $o.Current.IsEnabled) { break }; Start-Sleep -Milliseconds 700 }
Start-Sleep -Seconds 5
NoSurprise $m
Log '조회 끝'

# 7. 미리보기 켜고 출력. 미리보기 칸 = 초기화 단추 왼쪽 위에서 (9, 54)
$ini = Need (ByName $form '초기화') '초기화 단추'
$ir = Rect $ini
SetCheck ($ir.X + 9) ($ir.Y + 54) $true '미리보기'
ClickEl (Need (ByName $form '출력') '출력 단추')
$pv = WaitFor { NoSurprise $m; ByName $m '출력 미리보기' } 180 '출력 미리보기 창'   # 100쪽 넘게 만드느라 오래 걸릴 수 있음
Start-Sleep -Seconds 3
Start-Sleep -Seconds 2
$pr = Rect $pv
Log '출력 미리보기 열림'

# 8. 변환 ▼ → XLSX 파일 (6번째). 미리보기 창 왼쪽 위 기준 변환 (478,128), XLSX (534,368)
Click ($pr.X + 478) ($pr.Y + 128); Start-Sleep -Milliseconds 900
Click ($pr.X + 534) ($pr.Y + 368)
$opt = WaitFor { ByName $m 'XLSX 내보내기 옵션' } 10 'XLSX 내보내기 옵션 창'
ClickEl (Need (ByName $opt '확인') 'XLSX 옵션 확인 단추')

# 9. 다른 이름으로 저장: 임시 이름으로 저장 → 나중에 OutPath 로 옮김 (덮어쓰기 질문을 피함)
$sa = WaitFor { ByName $m '다른 이름으로 저장' } 15 '다른 이름으로 저장 창'
Start-Sleep -Milliseconds 800
# 임시 파일은 재고현황 폴더 밖(TEMP)에 둠: 폴더 자동 읽기가 쓰는 중인 파일을 읽지 않게
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('이팜저장_' + (Get-Date -Format 'HHmmssfff') + '.xlsx')
$host1 = Need (ById $sa 'FileNameControlHost') '파일 이름 칸'
$hr = Rect $host1
Front
Click ($hr.X + 40) ($hr.Y + $hr.Height/2); Start-Sleep -Milliseconds 300
Set-Clipboard -Value $tmp
[System.Windows.Forms.SendKeys]::SendWait('^a'); Start-Sleep -Milliseconds 150
[System.Windows.Forms.SendKeys]::SendWait('^v'); Start-Sleep -Milliseconds 500
$fnv = $sa.FindFirst($Scope::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object System.Windows.Automation.PropertyCondition($A::AutomationIdProperty, '1001')), (New-Object System.Windows.Automation.PropertyCondition($A::ControlTypeProperty, [System.Windows.Automation.ControlType]::Pane)))))
if (-not $fnv -or $fnv.Current.Name -ne $tmp) { Retry "파일 이름이 안 들어감 (지금: '$($fnv.Current.Name)')" }
# 저장 단추: 이름 '저장(S)' + 종류 Pane (파일 목록 항목도 AutomationId 1 이라 id 로 찾으면 안 됨)
ClickEl (Need (ByNameType $sa '저장(S)' ([System.Windows.Automation.ControlType]::Pane)) '저장(S) 단추')
Start-Sleep -Seconds 1
NoSurprise $m

# 10. "이 파일을 여시겠습니까?" → 아니오
$q = WaitFor { ByName $m '내보내기' } 120 '내보내기 완료 질문 창'
ClickEl (Need (ByName $q '아니오(N)') '아니오(N) 단추')
WaitGone { ByName $m '내보내기' } 5 '내보내기 질문 창'

# 11. 미리보기 닫기 (미리보기 창 왼쪽 위 기준 닫기 (830,108))
$pv = ByName $m '출력 미리보기'
# 이 화면 미리보기는 단추 배열이 재고현황 것과 달라 닫기 = (738,108). 안 닫히면 창 닫기(X와 같음)
if ($pv) { $pr = Rect $pv; Click ($pr.X + 738) ($pr.Y + 108); Start-Sleep -Seconds 2; $pv = ByName $m '출력 미리보기'; if ($pv) { CloseWin $pv }; WaitGone { ByName $m '출력 미리보기' } 8 '출력 미리보기 창' }

# 12. 임시 파일 → OutPath, 확인
if (-not (Test-Path $tmp)) { Fail "저장된 파일이 없음: $tmp" }
Move-Item -LiteralPath $tmp -Destination $OutPath -Force
$fi = Get-Item -LiteralPath $OutPath
if (((Get-Date) - $fi.LastWriteTime).TotalSeconds -gt 120) { Fail '파일 시각이 2분보다 오래됨' }
$chk = $null; try { $chk = CheckXlsx $OutPath } catch {}
if (-not $chk) { Fail '저장된 엑셀을 못 읽음' }
if (-not ($chk.Header -contains '유효기간') -or -not ($chk.Header -contains '약품코드')) { Fail ('유효기간·약품코드 칸이 없는 파일: ' + ($chk.Header -join ',')) }
if ($chk.Rows -lt 300) { Fail "자료가 $($chk.Rows)줄뿐 — 조회 조건 확인 필요" }
Log "성공: $OutPath ($([int]($fi.Length/1KB))KB, 약품 $($chk.Rows)줄)"
exit 0
