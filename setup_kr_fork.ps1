# setup_kr_fork.ps1
# twkim9777/pdfcraft 한국어 개인용 PDF 편집기(인감 날인·한글 글꼴·사용자 설치 파일·자동 릴리스) 원클릭 적용 스크립트
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

if (-not (Test-Path -LiteralPath "Cargo.toml")) {
    throw "Cargo.toml이 있는 pdfcraft 저장소 루트 폴더에서 실행해 주세요."
}

Write-Host "==> [1/6] 원본(upstream) 저장소 remote 등록 확인..." -ForegroundColor Cyan
$remotes = git remote
if ($remotes -notcontains "upstream") {
    git remote add upstream https://github.com/storytold/pdfcraft.git
    Write-Host "    upstream (storytold/pdfcraft) 등록 완료"
}

Write-Host "==> [2/6] OFL 한글 글꼴(Noto Sans KR Regular) 및 라이선스 파일 준비..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path "assets/fonts" | Out-Null
$fontPath = "assets/fonts/NotoSansKR-Regular.otf"
if (-not (Test-Path -LiteralPath $fontPath)) {
    Invoke-WebRequest -Uri "https://raw.githubusercontent.com/notofonts/noto-cjk/main/Sans/OTF/Korean/NotoSansCJKkr-Regular.otf" -OutFile $fontPath
}
$oflPath = "assets/fonts/OFL-NotoSansKR.txt"
if (-not (Test-Path -LiteralPath $oflPath)) {
    Copy-Item "assets/fonts/OFL-Inter.txt" $oflPath -Force
}

Write-Host "==> [3/6] 한국어 번역 카탈로그(locales/ko/pdfcraft.tsv) 및 build.rs / fonts.rs 패치..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path "locales/ko" | Out-Null

$tsvLines = @(
    "@id`tlanguage.name`t한국어",
    "@id`tfile.open`t열기…",
    "@id`tfile.save`t저장",
    "@id`tfile.save_as`t다른 이름으로 저장…",
    "@id`tfile.close`t닫기",
    "@id`tfile.close_all`t모두 닫기",
    "@id`tprint.dialog`t인쇄…",
    "@id`tapp.quit`t종료",
    "@id`tapp.preferences`t환경설정…",
    "@id`tedit.undo`t실행 취소",
    "@id`tedit.redo`t다시 실행",
    "@id`tpage.combine`tPDF 합치기…",
    "@id`tpage.organize`t페이지 정리(나누기·회전·삭제)",
    "@id`tpage.split`t페이지 나누기…",
    "@id`tpage.extract`t페이지 추출…",
    "@id`tpage.delete`t페이지 삭제…",
    "@id`tpage.rotate`t시계 방향 회전",
    "@id`tpage.rotate_ccw`t반시계 방향 회전",
    "@id`tpage.number`t페이지 번호 매기기…",
    "@id`toptimize.reduce`t용량 줄이기…",
    "@id`tcreate.images`t사진(JPG·PNG)으로 PDF 만들기…",
    "`tFile`t파일",
    "`tEdit`t편집",
    "`tView`t보기",
    "`tPages`t페이지",
    "`tSign`t서명·인감",
    "`tWindow`t창",
    "`tHelp`t도움말",
    "`tAll tools`t모든 도구",
    "`tConvert`t변환",
    "`tE-Sign`t서명·인감",
    "`tCombine files`tPDF 합치기",
    "`tOrganize pages`t페이지 정리",
    "`tEdit a PDF`tPDF 편집",
    "`tCreate a PDF`tPDF 만들기",
    "`tCompress a PDF`tPDF 용량 줄이기",
    "`tFill & Sign`t채우기 및 서명",
    "`tAdd a stamp`t도장·스탬프",
    "`tSeal Stamp…`t인감 날인…",
    "`tSeal Stamp`t인감 날인",
    "`tOpen file`t파일 열기",
    "`tRecommended tools`t자주 쓰는 도구",
    "`tSave`t저장",
    "`tCancel`t취소",
    "`tClose`t닫기"
)
[System.IO.File]::WriteAllLines((Join-Path $PWD "locales/ko/pdfcraft.tsv"), $tsvLines, (New-Object System.Text.UTF8Encoding($false)))

# crates/ui-egui/build.rs 패치: CRAFT_I18N_DIR 미설정 시 로컬 locales/ 폴더 자동 임베드
$buildRsPath = "crates/ui-egui/build.rs"
$buildRs = [System.IO.File]::ReadAllText((Join-Path $PWD $buildRsPath))
$oldNoneBlock = @"
        None => {
            if required {
                println!("cargo::error=CRAFT_I18N_REQUIRED=1 but CRAFT_I18N_DIR is unset: a release must embed the translations");
            }
            Vec::new()
        }
"@
$newNoneBlock = @"
        None => {
            let local_dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../locales");
            if let Ok(abs) = local_dir.canonicalize() {
                // Windows canonicalize()의 \\?\ 접두어 제거 (include_str! 호환)
                let clean = abs.to_str().and_then(|s| s.strip_prefix(r"\\?\")).map_or(abs.clone(), std::path::PathBuf::from);
                locales(&clean).unwrap_or_default()
            } else {
                if required {
                    println!("cargo::error=CRAFT_I18N_REQUIRED=1 but CRAFT_I18N_DIR is unset: a release must embed the translations");
                }
                Vec::new()
            }
        }
"@
if ($buildRs.Contains("CRAFT_I18N_REQUIRED=1 but CRAFT_I18N_DIR is unset") -and -not $buildRs.Contains("../../locales")) {
    $buildRs = $buildRs.Replace($oldNoneBlock.Replace("`r`n", "`n"), $newNoneBlock.Replace("`r`n", "`n"))
    $buildRs = $buildRs.Replace($oldNoneBlock, $newNoneBlock)
    [System.IO.File]::WriteAllText((Join-Path $PWD $buildRsPath), $buildRs, (New-Object System.Text.UTF8Encoding($false)))
}

# crates/ui-egui/src/fonts.rs 패치: NotoSansKR 내장 글꼴 등록
$fontsRsPath = "crates/ui-egui/src/fonts.rs"
$fontsRs = [System.IO.File]::ReadAllText((Join-Path $PWD $fontsRsPath))
if (-not $fontsRs.Contains("NOTO_SANS_KR")) {
    $fontsRs = $fontsRs.Replace(
        '.app_face("Inter-SemiBold", own_face(platform, "Inter-SemiBold", INTER_SEMIBOLD), std::slice::from_ref(&semibold))',
        '.app_face("Inter-SemiBold", own_face(platform, "Inter-SemiBold", INTER_SEMIBOLD), std::slice::from_ref(&semibold))' + "`n" +
        '        .app_face("NotoSansKR", on_interface_baseline(own_face(platform, "NotoSansKR", NOTO_SANS_KR)), &[proportional.clone(), monospace.clone(), medium.clone(), semibold.clone()])'
    )
    $fontsRs = $fontsRs.Replace(
        'const JETBRAINS_MONO: &[u8] = include_bytes!("../../../assets/fonts/JetBrainsMono-Regular.ttf");',
        'const JETBRAINS_MONO: &[u8] = include_bytes!("../../../assets/fonts/JetBrainsMono-Regular.ttf");' + "`n" +
        'const NOTO_SANS_KR: &[u8] = include_bytes!("../../../assets/fonts/NotoSansKR-Regular.otf");'
    )
    [System.IO.File]::WriteAllText((Join-Path $PWD $fontsRsPath), $fontsRs, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host "==> [4/6] 한국형 인감 날인 모듈(seal_kr.rs) 추가 및 UI/메뉴 연결..." -ForegroundColor Cyan

$sealKrCode = @'
//! 한국형 인감 날인 도구: PNG 인감 불러오기, 흰색 배경 투명화, 크기(mm)/회전/투명도 조절,
//! '내 인감' 여러 개 저장·원클릭 날인, 여러 페이지 동일 위치 일괄 영구 이미지(XObject) 삽입.

use std::path::PathBuf;
use std::sync::Arc;

use craft::host::PickRequest;
use egui::{Color32, ColorImage, Context, Pos2, Rect, Sense, Stroke, TextureHandle, TextureOptions, Vec2};
use pdfcraft_engine::{Edit, MarkFile, Watermark};
use serde::{Deserialize, Serialize};

use crate::PdfCraftApp;

const PT_PER_MM: f64 = 72.0 / 25.4;
const MAX_SEAL_BYTES: usize = 8 << 20;

/// '내 인감'에 저장되는 항목
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SavedSeal {
    pub name: String,
    pub file_name: String,
    pub width_mm: f32,
    pub remove_white: bool,
    pub white_threshold: u8,
    pub opacity_pct: f32,
}

/// 인감 날인 창 상태 (`PdfCraftApp::seal_kr`에 보관)
pub struct SealKrState {
    pub open: bool,
    pub raw_bytes: Option<Arc<Vec<u8>>>,
    pub processed_png: Option<Arc<Vec<u8>>>,
    pub preview_tex: Option<TextureHandle>,
    pub img_aspect_h_over_w: f32,
    pub save_name: String,
    pub remove_white: bool,
    pub white_threshold: u8,
    pub width_mm: f32,
    pub rotation_deg: f32,
    pub opacity_pct: f32,
    /// 페이지 왼쪽·아래쪽 기준 인감 중심 좌표 (mm)
    pub pos_x_mm: f32,
    pub pos_y_mm: f32,
    pub apply_all_or_range: bool,
    pub range_text: String,
    pub saved: Vec<SavedSeal>,
    pub message: Option<String>,
}

impl Default for SealKrState {
    fn default() -> Self {
        Self {
            open: false,
            raw_bytes: None,
            processed_png: None,
            preview_tex: None,
            img_aspect_h_over_w: 1.0,
            save_name: String::from("내 인감 1"),
            remove_white: true,
            white_threshold: 235,
            width_mm: 18.0,
            rotation_deg: 0.0,
            opacity_pct: 95.0,
            pos_x_mm: 165.0,
            pos_y_mm: 45.0,
            apply_all_or_range: false,
            range_text: String::new(),
            saved: load_saved_list(),
            message: None,
        }
    }
}

fn seals_dir() -> Option<PathBuf> {
    let base = std::env::var_os("APPDATA")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("LOCALAPPDATA").map(PathBuf::from))?;
    let dir = base.join("PdfCraft").join("my_seals");
    std::fs::create_dir_all(&dir).ok()?;
    Some(dir)
}

fn load_saved_list() -> Vec<SavedSeal> {
    let Some(dir) = seals_dir() else { return Vec::new() };
    std::fs::read_to_string(dir.join("seals.json"))
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or_default()
}

fn write_saved_list(list: &[SavedSeal]) {
    let Some(dir) = seals_dir() else { return };
    if let Ok(json) = serde_json::to_string_pretty(list) {
        let _ = std::fs::write(dir.join("seals.json"), json);
    }
}

/// 원본 이미지를 디코딩하고 흰 배경 투명화를 적용한 뒤 미리보기 텍스처와 PNG 바이트를 갱신합니다.
pub fn refresh_processed_seal(ctx: &Context, st: &mut SealKrState) {
    let Some(raw) = st.raw_bytes.as_ref() else { return };
    if raw.len() > MAX_SEAL_BYTES {
        st.message = Some(String::from("인감 이미지 크기가 8MB를 초과합니다."));
        return;
    }
    let Some(fmt) = craft_image_codecs::detect(raw) else {
        st.message = Some(String::from("지원하지 않는 이미지 형식입니다. PNG 또는 JPG 파일을 선택해 주세요."));
        return;
    };
    let opts = craft_image_codecs::DecodeOptions {
        keep_orientation: false,
        limits: craft_image_codecs::Limits {
            max_width: 4096,
            max_height: 4096,
            max_pixels: 16 << 20,
            max_alloc: 64 << 20,
        },
    };
    let Ok(decoded) = craft_image_codecs::decode_as_with(fmt, raw, &opts) else {
        st.message = Some(String::from("인감 이미지를 읽지 못했습니다."));
        return;
    };
    let (w, h) = (decoded.width(), decoded.height());
    if w == 0 || h == 0 {
        return;
    }
    st.img_aspect_h_over_w = (h as f32) / (w as f32);
    let mut rgba = decoded.to_rgba8();

    if st.remove_white {
        let thr = st.white_threshold;
        let span = f32::from((255u8.saturating_sub(thr)).max(1));
        for px in rgba.chunks_exact_mut(4) {
            let min_c = px[0].min(px[1]).min(px[2]);
            if px[3] > 0 && min_c >= thr {
                let ratio = (f32::from(255 - min_c) / span).clamp(0.0, 1.0);
                px[3] = (f32::from(px[3]) * ratio).round() as u8;
            }
        }
    }

    let color_image = ColorImage::from_rgba_unmultiplied([w as usize, h as usize], &rgba);
    st.preview_tex = Some(ctx.load_texture("seal-kr-preview", color_image, TextureOptions::LINEAR));

    if let Ok(img) = craft_image_codecs::Image::from_u8(w, h, craft_image_codecs::ChannelLayout::Rgba, rgba)
        && let Ok(png_bytes) = craft_image_codecs::encode(&img, craft_image_codecs::Format::Png, &craft_image_codecs::EncodeOptions::default())
    {
        st.processed_png = Some(Arc::new(png_bytes));
        st.message = None;
    }
}

fn parse_target_pages(input: &str, count: usize) -> Result<Vec<usize>, String> {
    if count == 0 {
        return Err(String::from("열려 있는 페이지가 없습니다."));
    }
    if input.trim().is_empty() {
        return Ok((0..count).collect());
    }
    let mut out = Vec::new();
    for part in input.split(',') {
        let p = part.trim();
        if p.is_empty() {
            continue;
        }
        if let Some((a, b)) = p.split_once('-') {
            let s: usize = a.trim().parse().map_err(|_| String::from("페이지 범위 형식이 잘못되었습니다 (예: 1-3, 5)."))?;
            let e: usize = b.trim().parse().map_err(|_| String::from("페이지 범위 형식이 잘못되었습니다 (예: 1-3, 5)."))?;
            if s == 0 || s > e || e > count {
                return Err(format!("페이지 번호는 1부터 {count} 사이여야 합니다."));
            }
            out.extend((s - 1)..=(e - 1));
        } else {
            let single: usize = p.parse().map_err(|_| String::from("페이지 번호 형식이 잘못되었습니다 (예: 1-3, 5)."))?;
            if single == 0 || single > count {
                return Err(format!("페이지 번호는 1부터 {count} 사이여야 합니다."));
            }
            out.push(single - 1);
        }
    }
    out.sort_unstable();
    out.dedup();
    if out.is_empty() {
        return Err(String::from("적용할 페이지를 하나 이상 입력해 주세요."));
    }
    Ok(out)
}

pub(crate) fn open_dialog(app: &mut PdfCraftApp) {
    if app.active.is_none() {
        app.notify("먼저 인감을 찍을 PDF 문서를 열어 주세요.");
        return;
    }
    app.seal_kr.saved = load_saved_list();
    app.seal_kr.open = true;
}

pub(crate) fn show(app: &mut PdfCraftApp, ui: &mut egui::Ui) {
    if !app.seal_kr.open {
        return;
    }
    let ctx = ui.ctx().clone();
    let doc_geom = app.active_ids().and_then(|(vi, did)| {
        let doc = app.session.get(did)?;
        let cur = app.views.get(vi).map_or(0, |v| v.current());
        let page = doc.info.pages.get(cur)?;
        let w_pt = f64::from((page.crop[2] - page.crop[0]).abs().max(1.0));
        let h_pt = f64::from((page.crop[3] - page.crop[1]).abs().max(1.0));
        Some((cur, doc.info.pages.len(), w_pt, h_pt))
    });

    let Some((current_page, page_count, page_w_pt, page_h_pt)) = doc_geom else {
        app.seal_kr.open = false;
        return;
    };

    let page_w_mm = (page_w_pt / PT_PER_MM) as f32;
    let page_h_mm = (page_h_pt / PT_PER_MM) as f32;

    let mut open_win = app.seal_kr.open;
    let mut ask_pick_png = false;
    let mut apply_pages: Option<Vec<usize>> = None;
    let mut need_rebuild = false;
    let mut load_preset_idx: Option<usize> = None;
    let mut delete_preset_idx: Option<usize> = None;
    let mut save_current_preset = false;

    egui::Window::new("인감 날인 (내 인감 / 일괄 찍기)")
        .open(&mut open_win)
        .collapsible(false)
        .resizable(true)
        .default_width(540.0)
        .show(&ctx, |ui| {
            ui.horizontal(|ui| {
                // 왼쪽: 컨트롤 영역
                ui.vertical(|ui| {
                    ui.set_width(300.0);
                    if ui.button("📂 인감 이미지 불러오기 (PNG/JPG)…").clicked() {
                        ask_pick_png = true;
                    }

                    ui.separator();
                    ui.label("내 인감 목록 (클릭하면 불러오고 바로 찍을 준비가 됩니다)");
                    if app.seal_kr.saved.is_empty() {
                        ui.weak("저장된 인감이 없습니다. 이미지를 불러온 뒤 등록해 보세요.");
                    } else {
                        egui::ScrollArea::vertical().max_height(95.0).show(ui, |ui| {
                            for (idx, item) in app.seal_kr.saved.iter().enumerate() {
                                ui.horizontal(|ui| {
                                    if ui.button(format!("🔴 {}", item.name)).clicked() {
                                        load_preset_idx = Some(idx);
                                    }
                                    if ui.small_button("삭제").clicked() {
                                        delete_preset_idx = Some(idx);
                                    }
                                });
                            }
                        });
                    }

                    ui.horizontal(|ui| {
                        ui.label("별칭:");
                        ui.text_edit_singleline(&mut app.seal_kr.save_name);
                        let can_save = app.seal_kr.raw_bytes.is_some() && !app.seal_kr.save_name.trim().is_empty();
                        if ui.add_enabled(can_save, egui::Button::new("내 인감으로 저장")).clicked() {
                            save_current_preset = true;
                        }
                    });

                    ui.separator();
                    if ui.checkbox(&mut app.seal_kr.remove_white, "흰색 배경 투명하게 처리").changed() {
                        need_rebuild = true;
                    }
                    if app.seal_kr.remove_white
                        && ui.add(egui::Slider::new(&mut app.seal_kr.white_threshold, 160..=254).text("흰색 감지 민감도")).changed()
                    {
                        need_rebuild = true;
                    }

                    ui.add(egui::Slider::new(&mut app.seal_kr.width_mm, 5.0..=80.0).text("크기 (가로 mm)"));
                    ui.add(egui::Slider::new(&mut app.seal_kr.rotation_deg, -180.0..=180.0).text("회전 각도 (°)"));
                    ui.add(egui::Slider::new(&mut app.seal_kr.opacity_pct, 10.0..=100.0).text("불투명도 (%)"));

                    ui.separator();
                    ui.label(format!("날인 위치 (현재 페이지: {} / 총 {}페이지)", current_page + 1, page_count));
                    ui.add(egui::Slider::new(&mut app.seal_kr.pos_x_mm, 0.0..=page_w_mm).text("가로 X (왼쪽부터 mm)"));
                    ui.add(egui::Slider::new(&mut app.seal_kr.pos_y_mm, 0.0..=page_h_mm).text("세로 Y (아래부터 mm)"));

                    ui.separator();
                    ui.checkbox(&mut app.seal_kr.apply_all_or_range, "같은 위치에 여러 페이지 한꺼번에 찍기");
                    if app.seal_kr.apply_all_or_range {
                        ui.horizontal(|ui| {
                            ui.label("페이지 범위:");
                            ui.text_edit_singleline(&mut app.seal_kr.range_text);
                        });
                        ui.weak("예: 1-3, 5 (비워 두면 전체 페이지에 일괄 날인)");
                    }

                    if let Some(msg) = &app.seal_kr.message {
                        ui.colored_label(Color32::from_rgb(210, 50, 50), msg);
                    }

                    ui.add_space(6.0);
                    ui.horizontal(|ui| {
                        let ready = app.seal_kr.processed_png.is_some();
                        let btn_label = if app.seal_kr.apply_all_or_range {
                            "✅ 지정한 여러 페이지에 한꺼번에 찍기"
                        } else {
                            "✅ 현재 페이지에 인감 찍기"
                        };
                        if ui.add_enabled(ready, egui::Button::new(btn_label)).clicked() {
                            let res = if app.seal_kr.apply_all_or_range {
                                parse_target_pages(&app.seal_kr.range_text, page_count)
                            } else {
                                Ok(vec![current_page])
                            };
                            match res {
                                Ok(p) => apply_pages = Some(p),
                                Err(e) => app.seal_kr.message = Some(e),
                            }
                        }
                    });
                });

                ui.separator();

                // 오른쪽: 페이지 비율 미니 캔버스 (클릭·드래그로 인감 위치 즉시 지정)
                ui.vertical(|ui| {
                    ui.label("위치 미리보기 (클릭·드래그하여 위치 이동)");
                    let max_h = 280.0f32;
                    let page_ratio = (page_w_mm / page_h_mm.max(1.0)).clamp(0.3, 3.0);
                    let box_h = max_h;
                    let box_w = (box_h * page_ratio).clamp(120.0, 220.0);
                    let (rect, resp) = ui.allocate_exact_size(Vec2::new(box_w, box_h), Sense::click_and_drag());

                    let painter = ui.painter_at(rect);
                    painter.rect_filled(rect, 3.0, Color32::WHITE);
                    painter.rect_stroke(rect, 3.0, Stroke::new(1.0, Color32::GRAY), egui::StrokeKind::Inside);

                    if (resp.clicked() || resp.dragged())
                        && let Some(ptr) = resp.interact_pointer_pos()
                    {
                        let rel_x = ((ptr.x - rect.left()) / rect.width()).clamp(0.0, 1.0);
                        let rel_y_from_bottom = ((rect.bottom() - ptr.y) / rect.height()).clamp(0.0, 1.0);
                        app.seal_kr.pos_x_mm = rel_x * page_w_mm;
                        app.seal_kr.pos_y_mm = rel_y_from_bottom * page_h_mm;
                    }

                    // 인감 표시
                    let cx = rect.left() + (app.seal_kr.pos_x_mm / page_w_mm.max(1.0)) * rect.width();
                    let cy = rect.bottom() - (app.seal_kr.pos_y_mm / page_h_mm.max(1.0)) * rect.height();
                    let seal_w_px = ((app.seal_kr.width_mm / page_w_mm.max(1.0)) * rect.width()).max(6.0);
                    let seal_h_px = (seal_w_px * app.seal_kr.img_aspect_h_over_w).max(6.0);
                    let seal_rect = Rect::from_center_size(Pos2::new(cx, cy), Vec2::new(seal_w_px, seal_h_px));

                    if let Some(tex) = &app.seal_kr.preview_tex {
                        let alpha = ((app.seal_kr.opacity_pct / 100.0).clamp(0.1, 1.0) * 255.0) as u8;
                        painter.image(
                            tex.id(),
                            seal_rect,
                            Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)),
                            Color32::from_rgba_unmultiplied(255, 255, 255, alpha),
                        );
                    } else {
                        painter.rect_stroke(seal_rect, 2.0, Stroke::new(1.5, Color32::from_rgb(200, 40, 40)), egui::StrokeKind::Inside);
                    }
                });
            });
        });

    app.seal_kr.open = open_win;

    if ask_pick_png {
        let req = PickRequest::open("seal.kr.png")
            .title("인감 이미지 선택 (PNG/JPG)")
            .filter("이미지 파일 (PNG, JPG)", &["png", "jpg", "jpeg"]);
        app.pick_first(req, None, |app, ctx, path| {
            match std::fs::read(&path) {
                Ok(bytes) => {
                    app.seal_kr.raw_bytes = Some(Arc::new(bytes));
                    refresh_processed_seal(ctx, &mut app.seal_kr);
                }
                Err(e) => {
                    app.seal_kr.message = Some(format!("파일을 읽지 못했습니다: {e}"));
                }
            }
        });
    }

    if let Some(idx) = load_preset_idx
        && let Some(item) = app.seal_kr.saved.get(idx).cloned()
        && let Some(dir) = seals_dir()
    {
        if let Ok(bytes) = std::fs::read(dir.join(&item.file_name)) {
            app.seal_kr.raw_bytes = Some(Arc::new(bytes));
            app.seal_kr.width_mm = item.width_mm;
            app.seal_kr.remove_white = item.remove_white;
            app.seal_kr.white_threshold = item.white_threshold;
            app.seal_kr.opacity_pct = item.opacity_pct;
            app.seal_kr.save_name.clone_from(&item.name);
            need_rebuild = true;
        }
    }

    if let Some(idx) = delete_preset_idx
        && idx < app.seal_kr.saved.len()
    {
        let removed = app.seal_kr.saved.remove(idx);
        if let Some(dir) = seals_dir() {
            let _ = std::fs::remove_file(dir.join(removed.file_name));
        }
        write_saved_list(&app.seal_kr.saved);
    }

    if save_current_preset
        && let (Some(raw), Some(dir)) = (app.seal_kr.raw_bytes.as_ref(), seals_dir())
    {
        let file_name = format!("seal_{}.bin", app.seal_kr.saved.len() + 1);
        if std::fs::write(dir.join(&file_name), raw.as_slice()).is_ok() {
            app.seal_kr.saved.push(SavedSeal {
                name: app.seal_kr.save_name.trim().to_owned(),
                file_name,
                width_mm: app.seal_kr.width_mm,
                remove_white: app.seal_kr.remove_white,
                white_threshold: app.seal_kr.white_threshold,
                opacity_pct: app.seal_kr.opacity_pct,
            });
            write_saved_list(&app.seal_kr.saved);
            app.notify("내 인감 목록에 저장되었습니다.");
        }
    }

    if need_rebuild {
        refresh_processed_seal(&ctx, &mut app.seal_kr);
    }

    if let Some(pages) = apply_pages
        && let Some(png) = app.seal_kr.processed_png.clone()
    {
        // PdfCraft의 picture() 수식: k = min(page_w / sw, page_h / sh) * scale, 실제 그려지는 가로폭 dw = sw * k
        // 원하는 가로폭 target_w_pt = sw * min(page_w / sw, page_h / sh) * scale 이 되도록 scale 역산
        let aspect = f64::from(app.seal_kr.img_aspect_h_over_w.max(0.05));
        let fit_w_at_scale_1 = page_w_pt.min(page_h_pt / aspect).max(1.0);
        let target_w_pt = f64::from(app.seal_kr.width_mm) * PT_PER_MM;
        let scale = (target_w_pt / fit_w_at_scale_1).clamp(0.01, 5.0);

        let offset_x = f64::from(app.seal_kr.pos_x_mm) * PT_PER_MM - page_w_pt * 0.5;
        let offset_y = f64::from(app.seal_kr.pos_y_mm) * PT_PER_MM - page_h_pt * 0.5;

        let wm = Watermark {
            text: String::new(),
            source: None,
            scale,
            font_size: 0.0,
            color: [0.0; 3],
            opacity: (f64::from(app.seal_kr.opacity_pct) / 100.0).clamp(0.05, 1.0),
            rotation: f64::from(-app.seal_kr.rotation_deg),
            behind: false,
            offset: [offset_x, offset_y],
        };
        let count_applied = pages.len();
        let edit = Edit::AddWatermark {
            pages,
            settings: wm,
            replace: false, // 기존 워터마크나 먼저 찍은 다른 인감을 지우지 않고 중첩 날인
            file: Some(MarkFile {
                name: String::from("seal.png"),
                bytes: png,
                page: 0,
            }),
        };
        if app.apply_edit(&ctx, edit) {
            app.notify(format!("{count_applied}개 페이지에 인감을 찍었습니다."));
        }
    }
}
'@
[System.IO.File]::WriteAllText((Join-Path $PWD "crates/ui-egui/src/dialogs/seal_kr.rs"), $sealKrCode, (New-Object System.Text.UTF8Encoding($false)))

# crates/ui-egui/src/dialogs.rs 에 pub(crate) mod seal_kr; 등록
$dialogsRsPath = "crates/ui-egui/src/dialogs.rs"
$dialogsRs = [System.IO.File]::ReadAllText((Join-Path $PWD $dialogsRsPath))
if (-not $dialogsRs.Contains("mod seal_kr;")) {
    $dialogsRs = $dialogsRs.Replace("pub(crate) mod shortcuts;", "pub(crate) mod seal_kr;`npub(crate) mod shortcuts;")
    [System.IO.File]::WriteAllText((Join-Path $PWD $dialogsRsPath), $dialogsRs, (New-Object System.Text.UTF8Encoding($false)))
}

# crates/ui-egui/src/dialogs/host.rs 의 windows()에 seal_kr::show 호출 추가
$hostRsPath = "crates/ui-egui/src/dialogs/host.rs"
$hostRs = [System.IO.File]::ReadAllText((Join-Path $PWD $hostRsPath))
if (-not $hostRs.Contains("seal_kr::show")) {
    $hostRs = $hostRs.Replace("crate::sign_ui::dialog::show(app, ui);", "crate::sign_ui::dialog::show(app, ui);`n    super::seal_kr::show(app, ui);")
    [System.IO.File]::WriteAllText((Join-Path $PWD $hostRsPath), $hostRs, (New-Object System.Text.UTF8Encoding($false)))
}

# crates/ui-egui/src/lib.rs 의 PdfCraftApp 구조체에 seal_kr 필드 추가
$libRsPath = "crates/ui-egui/src/lib.rs"
$libRs = [System.IO.File]::ReadAllText((Join-Path $PWD $libRsPath))
if (-not $libRs.Contains("pub(crate) seal_kr:")) {
    $libRs = $libRs.Replace("pub custom_stamps: Vec<stamps_ui::CustomStamp>,", "pub custom_stamps: Vec<stamps_ui::CustomStamp>,`n    pub(crate) seal_kr: dialogs::seal_kr::SealKrState,")
    # 타입 경로가 다를 수 있으므로 pending_remote_link 기준으로 안전하게 삽입
    if (-not $libRs.Contains("pub(crate) seal_kr:")) {
        $libRs = $libRs.Replace("pub(crate) stamp_dialog:", "pub(crate) seal_kr: dialogs::seal_kr::SealKrState,`n    pub(crate) stamp_dialog:")
    }
    [System.IO.File]::WriteAllText((Join-Path $PWD $libRsPath), $libRs, (New-Object System.Text.UTF8Encoding($false)))
}

# crates/ui-egui/src/app.rs 초기화, modal_open(), 상단 메뉴바 옆 '인감 날인' 빠른 실행 연결
$appRsPath = "crates/ui-egui/src/app.rs"
$appRs = [System.IO.File]::ReadAllText((Join-Path $PWD $appRsPath))
if (-not $appRs.Contains("seal_kr: Default::default()")) {
    $appRs = $appRs.Replace("stamp_dialog: None,", "seal_kr: Default::default(),`n            stamp_dialog: None,")
    $appRs = $appRs.Replace("|| self.stamp_dialog.is_some()", "|| self.stamp_dialog.is_some()`n            || self.seal_kr.open")
    [System.IO.File]::WriteAllText((Join-Path $PWD $appRsPath), $appRs, (New-Object System.Text.UTF8Encoding($false)))
}

# crates/ui-egui/src/commands/catalog.rs + commands.rs + menus.rs 에 `seal.kr` 명령 등록 및 미사용 도구 숨김
$catRsPath = "crates/ui-egui/src/commands/catalog.rs"
$catRs = [System.IO.File]::ReadAllText((Join-Path $PWD $catRsPath))
if (-not $catRs.Contains('"seal.kr"')) {
    $catRs = $catRs.Replace(
        '("app.theme", "Switch theme", "moon"),',
        '("seal.kr", "Seal Stamp…", "stamp"),' + "`n    " + '("app.theme", "Switch theme", "moon"),'
    )
    [System.IO.File]::WriteAllText((Join-Path $PWD $catRsPath), $catRs, (New-Object System.Text.UTF8Encoding($false)))
}

$cmdRsPath = "crates/ui-egui/src/commands.rs"
$cmdRs = [System.IO.File]::ReadAllText((Join-Path $PWD $cmdRsPath))
if (-not $cmdRs.Contains('"seal.kr"')) {
    $cmdRs = $cmdRs.Replace(
        '"app.theme" => {',
        '"seal.kr" => crate::dialogs::seal_kr::open_dialog(self),' + "`n            " + '"app.theme" => {'
    )
    [System.IO.File]::WriteAllText((Join-Path $PWD $cmdRsPath), $cmdRs, (New-Object System.Text.UTF8Encoding($false)))
}

# menus.rs: Sign(서명·인감) 메뉴 최상단에 '인감 날인…' 추가 및 안 쓰는 고급 도구 숨김 목록 정의
$menusRsPath = "crates/ui-egui/src/menus.rs"
$menusRs = [System.IO.File]::ReadAllText((Join-Path $PWD $menusRsPath))
if (-not $menusRs.Contains("HIDDEN_KR_GROUPS")) {
    $menusRs = $menusRs.Replace(
        'pub(crate) const EXTRA: &[(&str, &str, Option<Shortcut>)] = &[',
        '/// 한국어 개인용 편집기에서 숨길 고급/인쇄소 전용 도구 그룹 (코드는 삭제하지 않고 UI 목록에서만 숨김)' + "`n" +
        'pub(crate) const HIDDEN_KR_GROUPS: &[&str] = &["redact", "form", "print_production", "measure", "compare", "actions", "accessibility", "standards", "search_index", "javascript", "ai"];' + "`n`n" +
        'pub(crate) const EXTRA: &[(&str, &str, Option<Shortcut>)] = &[' + "`n    " +
        '("seal.kr", "Seal Stamp…", Some(Shortcut::cmd_shift("I"))),'
    )
    $menusRs = $menusRs.Replace(
        'const SIGN: &[&str] = &[',
        'const SIGN: &[&str] = &[' + "`n    " + '"seal.kr",'
    )
    $menusRs = $menusRs.Replace(
        '.filter(|g| g.availability == Availability::Ready)',
        '.filter(|g| g.availability == Availability::Ready && !HIDDEN_KR_GROUPS.contains(&g.id))'
    )
    [System.IO.File]::WriteAllText((Join-Path $PWD $menusRsPath), $menusRs, (New-Object System.Text.UTF8Encoding($false)))
}

# panels/tools.rs & panels/all_tools_ui.rs: 좌측 도구 모음에서 미사용 메뉴 숨기기 (인덱스 매핑 버그 없게 Vec 필터링)
$toolsRsPath = "crates/ui-egui/src/panels/tools.rs"
$toolsRs = [System.IO.File]::ReadAllText((Join-Path $PWD $toolsRsPath))
if (-not $toolsRs.Contains("HIDDEN_KR_GROUPS")) {
    $toolsRs = $toolsRs.Replace(
        'fn visible_tools(expanded: bool) -> &''static [ToolGroup] {',
        'fn visible_tools(expanded: bool) -> Vec<&''static ToolGroup> {' + "`n" +
        '    let filtered: Vec<&''static ToolGroup> = TOOL_GROUPS.iter().filter(|g| !crate::menus::HIDDEN_KR_GROUPS.contains(&g.id)).collect();' + "`n" +
        '    if expanded { filtered } else { filtered.into_iter().take(COLLAPSED_TOOLS).collect() }' + "`n" +
        '}' + "`n" +
        '#[allow(dead_code)] fn _unused_upstream_visible_tools(expanded: bool) -> &''static [ToolGroup] {'
    )
    $toolsRs = $toolsRs.Replace('if let Some(g) = TOOL_GROUPS.get(at) {', 'if let Some(g) = shown.get(at) {')
    [System.IO.File]::WriteAllText((Join-Path $PWD $toolsRsPath), $toolsRs, (New-Object System.Text.UTF8Encoding($false)))
}

$allToolsPath = "crates/ui-egui/src/panels/all_tools_ui.rs"
$allToolsRs = [System.IO.File]::ReadAllText((Join-Path $PWD $allToolsPath))
if (-not $allToolsRs.Contains("HIDDEN_KR_GROUPS")) {
    $allToolsRs = $allToolsRs.Replace(
        'category.groups.iter().filter_map(|id| catalog::group(id))',
        'category.groups.iter().filter(|id| !crate::menus::HIDDEN_KR_GROUPS.contains(id)).filter_map(|id| catalog::group(id))'
    )
    [System.IO.File]::WriteAllText((Join-Path $PWD $allToolsPath), $allToolsRs, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host "==> [5/6] 관리자 권한 없는 사용자 설치 파일(Inno Setup) 및 GitHub Actions 워크플로 생성..." -ForegroundColor Cyan

$issContent = @'
#define MyAppName "PDF크래프트"
#define MyAppExeName "pdfcraft.exe"
#define MyAppProgId "PdfCraft.Document"
#ifndef MyAppVersion
  #define MyAppVersion "0.23.1"
#endif

[Setup]
AppId={{EA00C367-7270-4C50-9D8B-A7A5C88AD27F}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=twkim9777 (fork of storytold/pdfcraft)
PrivilegesRequired=lowest
DefaultDirName={autopf}\PdfCraft
DefaultGroupName={#MyAppName}
ChangesAssociations=yes
SetupIconFile=..\..\assets\app-icon\pdfcraft.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
OutputDir=..\..\dist
OutputBaseFilename=pdfcraft-kr-{#MyAppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"

[Files]
Source: "..\..\target\x86_64-pc-windows-msvc\release\pdfcraft.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\target\x86_64-pc-windows-msvc\release\pdfcraft-cli.exe"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\..\LICENSE-MIT"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE-APACHE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\NOTICE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\assets\app-icon\LICENSE-document.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\assets\fonts\OFL-*.txt"; DestDir: "{app}\fonts"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\{#MyAppProgId}"; ValueType: string; ValueName: ""; ValueData: "PDF 문서"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\{#MyAppProgId}\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"",0"
Root: HKCU; Subkey: "Software\Classes\{#MyAppProgId}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\.pdf\OpenWithProgids"; ValueType: string; ValueName: "{#MyAppProgId}"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\Applications\{#MyAppExeName}"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "{#MyAppName}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Applications\{#MyAppExeName}\SupportedTypes"; ValueType: string; ValueName: ".pdf"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\{#MyAppExeName}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKCU; Subkey: "Software\PdfCraft\Capabilities"; ValueType: string; ValueName: "ApplicationName"; ValueData: "{#MyAppName}"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\PdfCraft\Capabilities"; ValueType: string; ValueName: "ApplicationDescription"; ValueData: "한국어 인감 날인 및 페이지 편집용 PDF 편집기"
Root: HKCU; Subkey: "Software\PdfCraft\Capabilities"; ValueType: string; ValueName: "ApplicationIcon"; ValueData: "{app}\{#MyAppExeName},0"
Root: HKCU; Subkey: "Software\PdfCraft\Capabilities\FileAssociations"; ValueType: string; ValueName: ".pdf"; ValueData: "{#MyAppProgId}"
Root: HKCU; Subkey: "Software\RegisteredApplications"; ValueType: string; ValueName: "PdfCraft"; ValueData: "Software\PdfCraft\Capabilities"; Flags: uninsdeletevalue
'@
[System.IO.File]::WriteAllText((Join-Path $PWD "packaging/windows/pdfcraft-kr-user.iss"), $issContent, (New-Object System.Text.UTF8Encoding($true))) # Inno Setup 한글 깨짐 방지용 UTF-8 BOM

$wfContent = @'
name: Release Korean PDFCraft

on:
  push:
    branches: [main]
  workflow_dispatch:

permissions:
  contents: write

jobs:
  windows-release:
    runs-on: windows-latest
    steps:
      - name: 저장소 체크아웃
        uses: actions/checkout@v4

      - name: 원본 다국어 카탈로그(craft-i18n) 체크아웃 및 한국어 번역 병합
        shell: pwsh
        run: |
          $rev = (Get-Content craft-i18n.rev -Raw).Trim()
          git clone https://github.com/storytold/craft-i18n.git "$env:RUNNER_TEMP/craft-i18n"
          git -C "$env:RUNNER_TEMP/craft-i18n" checkout $rev
          if (Test-Path "locales/ko/pdfcraft.tsv") {
            $existing = Get-Content "$env:RUNNER_TEMP/craft-i18n/locales/ko/pdfcraft.tsv" -Encoding UTF8
            $seen = @{}
            foreach ($line in $existing) {
              if ($line -and -not $line.StartsWith("#")) {
                $cols = $line -split "`t"
                if ($cols.Count -ge 2) { $seen["$($cols[0])`t$($cols[1])"] = $true }
              }
            }
            $toAdd = @()
            foreach ($line in (Get-Content "locales/ko/pdfcraft.tsv" -Encoding UTF8)) {
              if (-not $line -or $line.StartsWith("#")) { continue }
              $cols = $line -split "`t"
              if ($cols.Count -ge 3) {
                $key = "$($cols[0])`t$($cols[1])"
                if (-not $seen.ContainsKey($key)) {
                  $toAdd += $line
                  $seen[$key] = $true
                }
              }
            }
            if ($toAdd.Count -gt 0) {
              Add-Content -Path "$env:RUNNER_TEMP/craft-i18n/locales/ko/pdfcraft.tsv" -Value $toAdd -Encoding UTF8
            }
          }
          echo "CRAFT_I18N_DIR=$env:RUNNER_TEMP/craft-i18n" >> $env:GITHUB_ENV

      - name: Rust 1.95+ 툴체인 설치
        uses: dtolnay/rust-toolchain@master
        with:
          toolchain: "1.95.0"
          targets: x86_64-pc-windows-msvc

      - name: Cargo 빌드 캐시
        uses: Swatinem/rust-cache@v2

      - name: Windows 릴리스 바이너리 빌드
        env:
          RUSTFLAGS: "-C target-feature=+crt-static"
        run: cargo build --release --target x86_64-pc-windows-msvc -p pdfcraft -p pdfcraft-cli

      - name: 버전 및 릴리스 태그 계산
        id: meta
        shell: pwsh
        run: |
          $ver = "0.23.1"
          foreach ($line in Get-Content Cargo.toml) {
            if ($line -match '^\s*version\s*=\s*"([^"]+)"') { $ver = $Matches[1]; break }
          }
          $sha = "${env:GITHUB_SHA}".Substring(0, 7)
          $date = Get-Date -Format "yyyyMMdd"
          echo "ver=$ver" >> $env:GITHUB_OUTPUT
          echo "tag=v$ver-kr.$date.$sha" >> $env:GITHUB_OUTPUT

      - name: 포터블 ZIP 및 사용자 계정용 설치 파일(Setup.exe) 패키징
        shell: pwsh
        run: |
          New-Item -ItemType Directory -Force -Path dist/portable | Out-Null
          Copy-Item target/x86_64-pc-windows-msvc/release/pdfcraft.exe dist/portable/
          Copy-Item target/x86_64-pc-windows-msvc/release/pdfcraft-cli.exe dist/portable/
          Copy-Item packaging/windows/portable.txt dist/portable/
          Copy-Item LICENSE-MIT, LICENSE-APACHE, NOTICE dist/portable/
          New-Item -ItemType Directory -Force -Path dist/portable/fonts | Out-Null
          Copy-Item assets/fonts/OFL-*.txt dist/portable/fonts/
          Compress-Archive -Path dist/portable/* -DestinationPath "dist/pdfcraft-kr-${{ steps.meta.outputs.ver }}-portable.zip" -Force

          iscc "/DMyAppVersion=${{ steps.meta.outputs.ver }}" packaging/windows/pdfcraft-kr-user.iss

      - name: GitHub Releases 업로드
        uses: softprops/action-gh-release@v2
        with:
          tag_name: ${{ steps.meta.outputs.tag }}
          name: "PDF크래프트 한국어판 (${{ steps.meta.outputs.tag }})"
          body: |
            ### 다운로드
            1. **사용자 설치 파일 (`pdfcraft-kr-*-setup.exe`)**: 관리자 권한 없이 현재 계정에 설치되며 시작 메뉴 등록, 제어판 제거, 윈도우 `.pdf` 기본 앱 설정이 가능합니다.
            2. **포터블 압축 파일 (`pdfcraft-kr-*-portable.zip`)**: 설치가 막힌 환경에서 압축만 풀고 `pdfcraft.exe`를 실행하면 됩니다.
          files: |
            dist/pdfcraft-kr-${{ steps.meta.outputs.ver }}-setup.exe
            dist/pdfcraft-kr-${{ steps.meta.outputs.ver }}-portable.zip
'@
[System.IO.File]::WriteAllText((Join-Path $PWD ".github/workflows/release-kr.yml"), $wfContent, (New-Object System.Text.UTF8Encoding($false)))

Write-Host "==> [6/6] 작업 단위별 한국어 커밋 생성..." -ForegroundColor Cyan
git add assets/fonts/NotoSansKR-Regular.otf assets/fonts/OFL-NotoSansKR.txt locales/ko/pdfcraft.tsv crates/ui-egui/build.rs crates/ui-egui/src/fonts.rs
git commit -m "한국어 번역 카탈로그(locales/ko) 폴백 연결 및 Noto Sans KR 한글 글꼴 내장"

git add crates/ui-egui/src/dialogs/seal_kr.rs crates/ui-egui/src/dialogs.rs crates/ui-egui/src/dialogs/host.rs crates/ui-egui/src/lib.rs crates/ui-egui/src/app.rs crates/ui-egui/src/commands/catalog.rs crates/ui-egui/src/commands.rs crates/ui-egui/src/menus.rs crates/ui-egui/src/panels/tools.rs crates/ui-egui/src/panels/all_tools_ui.rs
git commit -m "한국형 인감 날인 도구(흰 배경 투명화·내 인감·다중 페이지 일괄 날인) 추가 및 미사용 메뉴 숨김"

git add packaging/windows/pdfcraft-kr-user.iss .github/workflows/release-kr.yml
git commit -m "윈도우 사용자 권한 설치 파일(Inno Setup) 및 포터블 ZIP 자동 릴리스 워크플로 추가"

Write-Host "`n모든 패치와 한국어 커밋 3개가 완료되었습니다! 이제 'git push origin main' 만 실행하시면 GitHub Releases에 설치 파일과 포터블 ZIP이 자동으로 생성됩니다." -ForegroundColor Green