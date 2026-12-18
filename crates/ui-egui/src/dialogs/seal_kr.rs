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