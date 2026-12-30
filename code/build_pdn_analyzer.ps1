# PDN analyzer GUI v1.0
# Copyright (c) 2026 Istvan Nagy. Licensed under MIT.

$ErrorActionPreference = "Stop"

$ProjectDir = Join-Path $PSScriptRoot "pdn_analyzer"
$SrcDir     = Join-Path $ProjectDir "src"
$CargoCfg   = Join-Path $ProjectDir ".cargo"

Write-Host "=== Creating PDN Analyzer Rust Project in $ProjectDir ===" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $SrcDir | Out-Null
New-Item -ItemType Directory -Force -Path $CargoCfg | Out-Null

$IcoSrc = Join-Path $PSScriptRoot "pdna.ico"
$IcoDst = Join-Path $ProjectDir "pdna.ico"
if (Test-Path $IcoSrc) {
    Copy-Item -Force $IcoSrc $IcoDst
    Write-Host "Found pdna.ico -> copied for EXE & window icon embedding." -ForegroundColor Green
} else {
    Write-Host "Warning: pdna.ico not found next to script ($IcoSrc). Building without custom icon." -ForegroundColor Yellow
}

# -----------------------------------------------------------------------------
# 1. .cargo/config.toml (Single portable EXE with static CRT)
# -----------------------------------------------------------------------------
@'
[target.x86_64-pc-windows-msvc]
rustflags = ["-C", "target-feature=+crt-static"]
'@ | Set-Content -Path (Join-Path $CargoCfg "config.toml") -Encoding ASCII

# -----------------------------------------------------------------------------
# 2. Cargo.toml & build.rs
# -----------------------------------------------------------------------------
@'
[package]
name = "pdn_analyzer"
version = "1.0.0"
edition = "2021"
build = "build.rs"

[dependencies]
eframe = "0.29"
egui = "0.29"
num-complex = "0.4"
rustfft = "6.2"
rayon = "1.10"
rfd = "0.15"
winreg = "0.52"
image = { version = "0.25", default-features = false, features = ["ico", "png", "bmp"] }

[build-dependencies]
winresource = "0.1"

[profile.release]
opt-level = 3
lto = "thin"
codegen-units = 1
strip = "symbols"
'@ | Set-Content -Path (Join-Path $ProjectDir "Cargo.toml") -Encoding ASCII

@'
fn main() {
    println!("cargo::rustc-check-cfg=cfg(has_pdna_ico)");
    println!("cargo:rerun-if-changed=pdna.ico");
    if std::path::Path::new("pdna.ico").exists() {
        println!("cargo:rustc-cfg=has_pdna_ico");
        if std::env::var_os("CARGO_CFG_WINDOWS").is_some() {
            let mut res = winresource::WindowsResource::new();
            res.set_icon("pdna.ico");
            res.compile().expect("Failed to compile Windows icon resource");
        }
    }
}
'@ | Set-Content -Path (Join-Path $ProjectDir "build.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 3. src/model.rs
# -----------------------------------------------------------------------------
@'
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum VrmMode {
    LumpedRL,
    SParameter2Port,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum TargetMode {
    Calculated,
    Direct,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum ThemeChoice {
    AutoWin11,
    Light,
    Dark,
}

#[derive(Clone)]
pub struct CapBank {
    pub name: &'static str,
    pub is_bulk: bool,
    pub c_farads: f64,
    pub esr_ohms: f64,
    pub esl_henries: f64,
    pub lmount_henries: f64,
    pub qty: usize,
}

impl CapBank {
    pub fn srf_hz(&self) -> f64 {
        let l_tot = self.esl_henries + self.lmount_henries;
        if self.c_farads > 0.0 && l_tot > 0.0 {
            1.0 / (2.0 * std::f64::consts::PI * (self.c_farads * l_tot).sqrt())
        } else {
            0.0
        }
    }
}

#[derive(Clone)]
pub struct CapBankInputs {
    pub c: String,
    pub esr: String,
    pub esl: String,
    pub lmount: String,
    pub qty: String,
}

impl CapBankInputs {
    pub fn from_bank(b: &CapBank) -> Self {
        Self {
            c: format_si(b.c_farads),
            esr: format!("{:.4}", b.esr_ohms),
            esl: format_si(b.esl_henries),
            lmount: format_si(b.lmount_henries),
            qty: b.qty.to_string(),
        }
    }
}

#[derive(Clone)]
pub struct PdnParams {
    pub vrm_mode: VrmMode,
    pub vrm_r_ohms: f64,
    pub vrm_l_henries: f64,
    pub plane_dcr_ohms: f64,
    pub banks: Vec<CapBank>,
    pub target_mode: TargetMode,
    pub load_step_a: f64,
    pub delta_v_mv: f64,
    pub rise_time_us: f64,
    pub direct_z_target_ohms: f64,
    pub direct_fmax_mhz: f64,
    pub asic_pwr_pins: usize,
}

impl PdnParams {
    pub fn default_zero_qty() -> Self {
        let banks = vec![
            CapBank { name: "Bulk 1", is_bulk: true,  c_farads: 220e-6, esr_ohms: 0.005, esl_henries: 5.3e-9, lmount_henries: 0.4e-9, qty: 0 },
            CapBank { name: "Bulk 2", is_bulk: true,  c_farads: 47e-6,  esr_ohms: 0.003, esl_henries: 2.2e-9, lmount_henries: 0.4e-9, qty: 0 },
            CapBank { name: "MLCC 1", is_bulk: false, c_farads: 22e-6,  esr_ohms: 0.002, esl_henries: 0.2e-9, lmount_henries: 0.2e-9, qty: 0 },
            CapBank { name: "MLCC 2", is_bulk: false, c_farads: 4.7e-6, esr_ohms: 0.003, esl_henries: 0.4e-9, lmount_henries: 0.2e-9, qty: 0 },
            CapBank { name: "MLCC 3", is_bulk: false, c_farads: 1.0e-6, esr_ohms: 0.004, esl_henries: 0.2e-9, lmount_henries: 0.2e-9, qty: 0 },
            CapBank { name: "MLCC 4", is_bulk: false, c_farads: 100e-9, esr_ohms: 0.010, esl_henries: 0.1e-9, lmount_henries: 0.2e-9, qty: 0 },
            CapBank { name: "MLCC 5", is_bulk: false, c_farads: 47e-9,  esr_ohms: 0.010, esl_henries: 0.1e-9, lmount_henries: 0.2e-9, qty: 0 },
            CapBank { name: "MLCC 6", is_bulk: false, c_farads: 10e-9,  esr_ohms: 0.013, esl_henries: 0.1e-9, lmount_henries: 0.2e-9, qty: 0 },
        ];
        Self {
            vrm_mode: VrmMode::LumpedRL,
            vrm_r_ohms: 0.001,
            vrm_l_henries: 20e-9,
            plane_dcr_ohms: 0.002,
            banks,
            target_mode: TargetMode::Calculated,
            load_step_a: 100.0,
            delta_v_mv: 20.0,
            rise_time_us: 0.25,
            direct_z_target_ohms: (20.0 / 1000.0) / (100.0 * 0.63),
            direct_fmax_mhz: 2.0,
            asic_pwr_pins: 250,
        }
    }

    pub fn effective_z_target(&self) -> f64 {
        match self.target_mode {
            TargetMode::Calculated => {
                let dv = self.delta_v_mv.max(1e-6) / 1000.0;
                let di = self.load_step_a.max(1e-6);
                dv / (0.63 * di)
            }
            TargetMode::Direct => self.direct_z_target_ohms.max(1e-9),
        }
    }

    pub fn effective_fmax_hz(&self) -> f64 {
        match self.target_mode {
            TargetMode::Calculated => {
                let f_mhz = 1.0 / (2.0 * self.rise_time_us.max(1e-6));
                f_mhz * 1e6
            }
            TargetMode::Direct => self.direct_fmax_mhz.max(1e-4) * 1e6,
        }
    }

    pub fn spec_max_wf_volts(&self) -> f64 {
        self.delta_v_mv.max(1e-6) / 1000.0
    }
}

pub fn parse_eng_value(s: &str) -> Result<f64, String> {
    let trimmed = s.trim();
    if trimmed.is_empty() {
        return Err("Empty value".to_string());
    }
    let clean = trimmed
        .replace("Ohm", "")
        .replace("ohm", "")
        .replace('\u{03A9}', "")
        .replace('H', "")
        .replace('F', "");
    let clean = clean.trim();
    if let Ok(v) = clean.parse::<f64>() {
        return if v.is_finite() { Ok(v) } else { Err("Non-finite".to_string()) };
    }
    let last = clean.chars().last().unwrap();
    let mult = match last {
        'f' => 1e-15,
        'p' => 1e-12,
        'n' => 1e-9,
        'u' | '\u{00B5}' | '\u{03BC}' => 1e-6,
        'm' => 1e-3,
        'k' | 'K' => 1e3,
        'M' => 1e6,
        'G' => 1e9,
        _ => return Err(format!("Invalid number '{}'", s)),
    };
    let num_part = clean[..clean.len() - last.len_utf8()].trim();
    let val = num_part.parse::<f64>().map_err(|_| format!("Invalid number '{}'", s))?;
    if val.is_finite() {
        Ok(val * mult)
    } else {
        Err("Non-finite".to_string())
    }
}

pub fn format_si(val: f64) -> String {
    if val == 0.0 {
        return "0".to_string();
    }
    let av = val.abs();
    if av >= 1.0 {
        format!("{:.4}", val)
    } else if av >= 1e-3 {
        format!("{:.4}m", val * 1e3)
    } else if av >= 1e-6 {
        format!("{:.4}u", val * 1e6)
    } else if av >= 1e-9 {
        format!("{:.4}n", val * 1e9)
    } else {
        format!("{:.4}p", val * 1e12)
    }
}

pub fn format_freq_short(f_hz: f64) -> String {
    if f_hz >= 1e9 {
        format!("{:.3}G", f_hz / 1e9)
    } else if f_hz >= 1e6 {
        format!("{:.3}M", f_hz / 1e6)
    } else if f_hz >= 1e3 {
        format!("{:.3}k", f_hz / 1e3)
    } else {
        format!("{:.1}", f_hz)
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "model.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 4. src/spar.rs (Bode 100 2-port shunt-through Touchstone .s2p parser)
# -----------------------------------------------------------------------------
@'
use num_complex::Complex64;
use std::path::Path;

#[derive(Clone)]
pub struct VrmS2pModel {
    pub file_name: String,
    pub freqs_hz: Vec<f64>,
    pub z_vrm: Vec<Complex64>,
    pub z0: f64,
}

#[derive(Clone, Copy)]
enum SParamFormat {
    RI,
    MA,
    DB,
}

impl VrmS2pModel {
    pub fn from_file(path: &Path) -> Result<Self, String> {
        let content = std::fs::read_to_string(path)
            .map_err(|e| format!("Failed to read S2P file: {}", e))?;

        let mut freq_mult = 1e9_f64;
        let mut fmt = SParamFormat::MA;
        let mut z0 = 50.0_f64;
        let mut tokens: Vec<f64> = Vec::new();

        for raw_line in content.lines() {
            let line = match raw_line.find('!') {
                Some(idx) => &raw_line[..idx],
                None => raw_line,
            }
            .trim();

            if line.is_empty() {
                continue;
            }
            if line.starts_with('#') {
                let parts: Vec<String> = line[1..]
                    .split_whitespace()
                    .map(|s| s.to_ascii_uppercase())
                    .collect();
                let mut i = 0;
                while i < parts.len() {
                    match parts[i].as_str() {
                        "HZ" => freq_mult = 1.0,
                        "KHZ" => freq_mult = 1e3,
                        "MHZ" => freq_mult = 1e6,
                        "GHZ" => freq_mult = 1e9,
                        "RI" => fmt = SParamFormat::RI,
                        "MA" => fmt = SParamFormat::MA,
                        "DB" => fmt = SParamFormat::DB,
                        "R" => {
                            if i + 1 < parts.len() {
                                if let Ok(r_val) = parts[i + 1].parse::<f64>() {
                                    z0 = r_val;
                                }
                                i += 1;
                            }
                        }
                        _ => {}
                    }
                    i += 1;
                }
                continue;
            }
            if line.starts_with('[') {
                continue;
            }

            for tok in line.split_whitespace() {
                if let Ok(val) = tok.parse::<f64>() {
                    tokens.push(val);
                }
            }
        }

        if tokens.len() < 9 || tokens.len() % 9 != 0 {
            return Err(format!(
                "Expected 9 numeric values per 2-port row in .s2p (got {} tokens)",
                tokens.len()
            ));
        }

        let mut rows: Vec<(f64, Complex64)> = Vec::with_capacity(tokens.len() / 9);
        for chunk in tokens.chunks_exact(9) {
            let f_hz = chunk[0] * freq_mult;
            let s21 = to_complex(chunk[3], chunk[4], fmt);
            let denom = Complex64::new(1.0, 0.0) - s21;
            let z = if denom.norm() < 1e-12 {
                Complex64::new(1e6, 0.0)
            } else {
                (z0 * 0.5) * s21 / denom
            };
            rows.push((f_hz, z));
        }

        rows.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        let freqs_hz = rows.iter().map(|r| r.0).collect();
        let z_vrm = rows.iter().map(|r| r.1).collect();
        let file_name = path
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| "VRM.s2p".to_string());

        Ok(Self {
            file_name,
            freqs_hz,
            z_vrm,
            z0,
        })
    }

    pub fn eval_z(&self, f_hz: f64) -> Complex64 {
        if self.freqs_hz.is_empty() {
            return Complex64::new(1e-3, 0.0);
        }
        if f_hz <= self.freqs_hz[0] {
            return self.z_vrm[0];
        }
        let last = self.freqs_hz.len() - 1;
        if f_hz >= self.freqs_hz[last] {
            return self.z_vrm[last];
        }
        let idx = match self.freqs_hz.binary_search_by(|f| {
            f.partial_cmp(&f_hz).unwrap_or(std::cmp::Ordering::Equal)
        }) {
            Ok(i) => return self.z_vrm[i],
            Err(i) => i,
        };
        let f0 = self.freqs_hz[idx - 1];
        let f1 = self.freqs_hz[idx];
        let t = if f0 > 0.0 && f1 > f0 {
            (f_hz.ln() - f0.ln()) / (f1.ln() - f0.ln())
        } else if f1 > f0 {
            (f_hz - f0) / (f1 - f0)
        } else {
            0.0
        };
        self.z_vrm[idx - 1] * (1.0 - t) + self.z_vrm[idx] * t
    }
}

fn to_complex(a: f64, b: f64, fmt: SParamFormat) -> Complex64 {
    match fmt {
        SParamFormat::RI => Complex64::new(a, b),
        SParamFormat::MA => {
            let rad = b.to_radians();
            Complex64::new(a * rad.cos(), a * rad.sin())
        }
        SParamFormat::DB => {
            let mag = 10.0_f64.powf(a / 20.0);
            let rad = b.to_radians();
            Complex64::new(mag * rad.cos(), mag * rad.sin())
        }
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "spar.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 5. src/solver.rs (1024-pt log MNA AC solver, Total C, Max Q, Flatness, Margins)
# -----------------------------------------------------------------------------
@'
use crate::model::{PdnParams, VrmMode};
use crate::spar::VrmS2pModel;
use num_complex::Complex64;
use std::f64::consts::PI;

pub const N_LOG_POINTS: usize = 1024;
pub const F_START_HZ: f64 = 100.0;
pub const F_STOP_HZ: f64 = 300e6;

#[derive(Clone)]
pub struct SimulationResult {
    pub freqs_hz: Vec<f64>,
    pub z_pdn: Vec<Complex64>,
    pub z_mag: Vec<f64>,
    pub z_target_val: f64,
    pub fmax_hz: f64,
    pub z_margin_min_ohms: f64,
    pub z_margin_freq_hz: f64,
    pub pass_z: bool,
    pub max_q: f64,
    pub pass_q: bool,
    pub bank_q_pairs: Vec<(String, f64)>,
    pub combined_flatness: f64,
    pub int_zdev_rel: f64,
    pub int_pr_pk: f64,
    pub int_sr_pk: f64,
    pub total_cap_farads: f64,
    pub total_bulk_cap_farads: f64,
    pub total_mlcc_cap_farads: f64,
    pub total_bulk_qty: usize,
    pub total_mlcc_qty: usize,
}

pub fn build_log_freqs() -> Vec<f64> {
    let ratio = F_STOP_HZ / F_START_HZ;
    let denom = (N_LOG_POINTS - 1) as f64;
    (0..N_LOG_POINTS)
        .map(|i| F_START_HZ * ratio.powf(i as f64 / denom))
        .collect()
}

pub fn solve_pdn_ac(
    params: &PdnParams,
    vrm_s2p: Option<&VrmS2pModel>,
    freqs_hz: &[f64],
) -> SimulationResult {
    let y_plane = Complex64::new(1.0 / params.plane_dcr_ohms.max(1e-12), 0.0);
    let mut z_pdn = Vec::with_capacity(freqs_hz.len());
    let mut z_mag = Vec::with_capacity(freqs_hz.len());

    let mut total_bulk_cap_farads = 0.0_f64;
    let mut total_mlcc_cap_farads = 0.0_f64;
    let mut total_bulk_qty = 0usize;
    let mut total_mlcc_qty = 0usize;
    for b in &params.banks {
        if b.qty > 0 {
            let bank_c = b.c_farads * (b.qty as f64);
            if b.is_bulk {
                total_bulk_cap_farads += bank_c;
                total_bulk_qty += b.qty;
            } else {
                total_mlcc_cap_farads += bank_c;
                total_mlcc_qty += b.qty;
            }
        }
    }
    let total_cap_farads = total_bulk_cap_farads + total_mlcc_cap_farads;

    let active_banks: Vec<(f64, f64, f64)> = params
        .banks
        .iter()
        .filter(|b| b.qty > 0)
        .map(|b| {
            let n = b.qty as f64;
            let r_eff = b.esr_ohms / n;
            let l_eff = (b.esl_henries + b.lmount_henries) / n;
            let c_eff = b.c_farads * n;
            (r_eff, l_eff, c_eff)
        })
        .collect();

    for &f in freqs_hz {
        let w = 2.0 * PI * f;

        let z_vrm = match params.vrm_mode {
            VrmMode::LumpedRL => Complex64::new(params.vrm_r_ohms.max(1e-12), w * params.vrm_l_henries),
            VrmMode::SParameter2Port => {
                if let Some(s2p) = vrm_s2p {
                    let z = s2p.eval_z(f);
                    if z.norm() < 1e-12 {
                        Complex64::new(1e-12, 0.0)
                    } else {
                        z
                    }
                } else {
                    Complex64::new(params.vrm_r_ohms.max(1e-12), w * params.vrm_l_henries)
                }
            }
        };
        let y_vrm = Complex64::new(1.0, 0.0) / z_vrm;

        let mut y_caps = Complex64::new(0.0, 0.0);
        for &(r_eff, l_eff, c_eff) in &active_banks {
            let x_l = w * l_eff;
            let x_c = if c_eff > 0.0 && w > 0.0 {
                -1.0 / (w * c_eff)
            } else {
                0.0
            };
            let z_bank = Complex64::new(r_eff, x_l + x_c);
            y_caps += Complex64::new(1.0, 0.0) / z_bank;
        }

        let a = y_vrm + y_plane;
        let b = -y_plane;
        let d = y_plane + y_caps;
        let det = a * d - b * b;
        let z_node2 = if det.norm() < 1e-30 {
            Complex64::new(1e6, 0.0)
        } else {
            a / det
        };

        z_mag.push(z_node2.norm());
        z_pdn.push(z_node2);
    }

    let z_target_val = params.effective_z_target();
    let fmax_hz = params.effective_fmax_hz();

    let (z_margin_min_ohms, z_margin_freq_hz, pass_z) =
        compute_z_margins(freqs_hz, &z_mag, z_target_val, fmax_hz);

    let (max_q, bank_q_pairs) = compute_max_q(params);
    let pass_q = max_q <= 2.5;

    let (combined_flatness, int_zdev_rel, int_pr_pk, int_sr_pk) =
        compute_flatness(freqs_hz, &z_pdn, &z_mag, fmax_hz);

    SimulationResult {
        freqs_hz: freqs_hz.to_vec(),
        z_pdn,
        z_mag,
        z_target_val,
        fmax_hz,
        z_margin_min_ohms,
        z_margin_freq_hz,
        pass_z,
        max_q,
        pass_q,
        bank_q_pairs,
        combined_flatness,
        int_zdev_rel,
        int_pr_pk,
        int_sr_pk,
        total_cap_farads,
        total_bulk_cap_farads,
        total_mlcc_cap_farads,
        total_bulk_qty,
        total_mlcc_qty,
    }
}

pub fn compute_z_margins(
    freqs_hz: &[f64],
    z_mag: &[f64],
    z_target_val: f64,
    fmax_hz: f64,
) -> (f64, f64, bool) {
    let mut z_margin_min_ohms = f64::INFINITY;
    let mut z_margin_freq_hz = freqs_hz[0];
    for (&f, &zm) in freqs_hz.iter().zip(z_mag.iter()) {
        if f <= fmax_hz * 1.002 {
            let margin = z_target_val - zm;
            if margin < z_margin_min_ohms {
                z_margin_min_ohms = margin;
                z_margin_freq_hz = f;
            }
        }
    }
    if !z_margin_min_ohms.is_finite() {
        z_margin_min_ohms = z_target_val - z_mag[0];
    }
    let pass_z = z_margin_min_ohms >= 0.0;
    (z_margin_min_ohms, z_margin_freq_hz, pass_z)
}

fn compute_max_q(params: &PdnParams) -> (f64, Vec<(String, f64)>) {
    let active: Vec<&crate::model::CapBank> = params.banks.iter().filter(|b| b.qty > 0).collect();
    let mut max_q = 0.0_f64;
    let mut pairs = Vec::new();
    for w in active.windows(2) {
        let b1 = w[0];
        let b2 = w[1];
        let n1 = b1.qty as f64;
        let n2 = b2.qty as f64;
        let l1 = (b1.esl_henries + b1.lmount_henries) / n1;
        let c2 = b2.c_farads * n2;
        let r1 = b1.esr_ohms / n1;
        let r2 = b2.esr_ohms / n2;
        let r_sum = (r1 + r2).max(1e-12);
        let q = (l1 / c2.max(1e-18)).sqrt() / r_sum;
        if q > max_q {
            max_q = q;
        }
        pairs.push((format!("{} <-> {}", b1.name, b2.name), q));
    }
    (max_q, pairs)
}

fn runavg_centered(data: &[f64], width: usize) -> Vec<f64> {
    let n = data.len();
    let half = width / 2;
    let mut prefix = Vec::with_capacity(n + 1);
    prefix.push(0.0_f64);
    for &v in data {
        prefix.push(prefix.last().unwrap() + v);
    }
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        let start = i.saturating_sub(half);
        let end = (i + half + 1).min(n);
        out.push((prefix[end] - prefix[start]) / (end - start) as f64);
    }
    out
}

pub fn compute_flatness(
    freqs_hz: &[f64],
    z_pdn: &[Complex64],
    z_mag: &[f64],
    fmax_hz: f64,
) -> (f64, f64, f64, f64) {
    let n = z_mag.len();
    if n < 10 {
        return (0.0, 0.0, 0.0, 0.0);
    }

    let z_low = z_mag[1];
    let z_high = z_mag[n - 1];
    let z_delta = z_high - z_mag[n - 2];

    let mut ext = Vec::with_capacity(50 + n + 100);
    ext.resize(50, z_low);
    ext.extend_from_slice(z_mag);
    for k in 0..100 {
        ext.push((z_high + z_delta * k as f64).max(1e-12));
    }
    let fitted_ext = runavg_centered(&ext, 101);
    let z_fitted = &fitted_ext[50..50 + n];

    let mut z_dev_rel = vec![0.0_f64; n];
    let mut z_dev_rel2 = vec![0.0_f64; n];
    for i in 0..n {
        let denom = z_fitted[i].abs().max(1e-15);
        let dev = z_mag[i] - denom;
        z_dev_rel[i] = dev.abs() / denom;
        z_dev_rel2[i] = dev / denom;
    }

    let mut diffs_sign = vec![0.0_f64; n];
    for i in 0..n {
        let d = if i + 1 < n {
            (z_dev_rel2[i + 1] - z_dev_rel2[i]) / (freqs_hz[i + 1] - freqs_hz[i]).max(1e-12)
        } else {
            (z_dev_rel2[i] - z_dev_rel2[i - 1]) / (freqs_hz[i] - freqs_hz[i - 1]).max(1e-12)
        };
        let scaled = d * freqs_hz[i];
        diffs_sign[i] = if scaled > 1e-12 {
            1.0
        } else if scaled < -1e-12 {
            -1.0
        } else {
            0.0
        };
    }

    let mut diffsc = vec![0.0_f64; n];
    for i in 1..n {
        diffsc[i] = -(diffs_sign[i] - diffs_sign[i - 1]);
    }

    let phases: Vec<f64> = z_pdn.iter().map(|z| z.arg()).collect();
    let mut phase_diff = vec![0.0_f64; n];
    for i in 0..n {
        let dp = if i + 1 < n {
            let mut d = phases[i + 1] - phases[i];
            if d > PI { d -= 2.0 * PI; }
            if d < -PI { d += 2.0 * PI; }
            d / (freqs_hz[i + 1] - freqs_hz[i]).max(1e-12)
        } else {
            0.0
        };
        phase_diff[i] = (dp * freqs_hz[i]).abs();
    }

    let mut int_zdev_rel = 0.0_f64;
    let mut int_pr_pk = 0.0_f64;
    let mut int_sr_pk = 0.0_f64;
    let mut int_pr_q = 0.0_f64;
    let mut int_sr_q = 0.0_f64;

    for i in 0..n {
        if freqs_hz[i] > fmax_hz * 1.002 {
            continue;
        }
        int_zdev_rel += z_dev_rel[i];

        let pos_turn = 0.25_f64 * diffsc[i] * (1.0_f64 + diffsc[i].signum());
        let neg_turn = 0.25_f64 * (-diffsc[i]) * (1.0_f64 + (-diffsc[i]).signum());

        let pk_p = pos_turn * z_dev_rel2[i].abs();
        let pk_s = neg_turn * z_dev_rel2[i].abs();

        int_pr_pk += pk_p;
        int_sr_pk += pk_s;
        int_pr_q += phase_diff[i] * pk_p;
        int_sr_q += phase_diff[i] * pk_s;
    }

    let scale = 1.0 / (n as f64);
    let iz = (int_zdev_rel * scale).max(1e-9);
    let ip = (int_pr_pk * scale).max(1e-9);
    let is = (int_sr_pk * scale).max(1e-9);
    let ipq = (int_pr_q * scale).max(1e-9);
    let isq = (int_sr_q * scale).max(1e-9);

    let prod = (iz * ip * ipq * is * isq).max(1e-30);
    let combined_flatness = (20.0 + (1.0 / prod).log10()).clamp(-50.0, 100.0);

    (combined_flatness, int_zdev_rel, int_pr_pk, int_sr_pk)
}
'@ | Set-Content -Path (Join-Path $SrcDir "solver.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 6. src/rogue.rs (Prominence-based MTT + Upsampled 100Hz-step Linear RPT)
# -----------------------------------------------------------------------------
@'
use crate::solver::{F_START_HZ, F_STOP_HZ, N_LOG_POINTS, SimulationResult};
use num_complex::Complex64;
use rayon::prelude::*;
use rustfft::{num_complex::Complex, FftPlanner};
use std::time::Instant;

#[derive(Clone)]
pub struct RogueWaveResult {
    pub noise_mtt_v: f64,
    pub pass_mtt: bool,
    pub noise_rpt_v: f64,
    pub pass_rpt: bool,
    pub worst_noise_v: f64,
    pub pass_all: bool,
    pub rpt_elapsed_secs: f64,
    pub rpt_points: usize,
    pub mtt_peak_freqs_hz: Vec<f64>,
}

pub fn compute_mtt(sim: &SimulationResult, delta_current_a: f64, spec_max_wf_v: f64) -> (f64, bool, Vec<f64>) {
    let n = sim.z_mag.len();
    if n < 10 {
        return (0.0, true, Vec::new());
    }

    let z_low = sim.z_mag[1];
    let z_high = sim.z_mag[n - 1];
    let z_delta = z_high - sim.z_mag[n - 2];
    let mut f1 = Vec::with_capacity(50 + n + 100);
    f1.resize(50, z_low);
    f1.extend_from_slice(&sim.z_mag);
    for k in 0..100 {
        f1.push((z_high + z_delta * k as f64).max(1e-12));
    }

    let mut prefix = Vec::with_capacity(f1.len() + 1);
    prefix.push(0.0_f64);
    for &v in &f1 {
        prefix.push(prefix.last().unwrap() + v);
    }
    let mut baseline = vec![0.0_f64; n];
    for i in 0..n {
        let center = i + 50;
        let start = center.saturating_sub(50);
        let end = (center + 51).min(f1.len());
        baseline[i] = (prefix[end] - prefix[start]) / (end - start) as f64;
    }

    let fmax_cut = sim.fmax_hz * 1.002;
    let mut mtt5 = vec![0.0_f64; n];
    let mut peak_indices: Vec<usize> = Vec::new();
    let mut i = 1usize;
    while i + 1 < n {
        if sim.freqs_hz[i] > fmax_cut {
            break;
        }
        if sim.z_mag[i] > sim.z_mag[i - 1] * (1.0 + 1e-9) {
            let mut j = i;
            while j + 1 < n && (sim.z_mag[j + 1] - sim.z_mag[j]).abs() <= sim.z_mag[j] * 1e-9 {
                j += 1;
            }
            if j + 1 < n && sim.z_mag[j + 1] < sim.z_mag[j] * (1.0 - 1e-9) {
                let peak_idx = (i + j) / 2;
                let base_prom = (sim.z_mag[peak_idx] - baseline[peak_idx]) / baseline[peak_idx].max(1e-15);

                let l_min = sim.z_mag[peak_idx.saturating_sub(30)..peak_idx]
                    .iter()
                    .copied()
                    .fold(f64::INFINITY, f64::min);
                let r_min = sim.z_mag[(peak_idx + 1)..(peak_idx + 31).min(n)]
                    .iter()
                    .copied()
                    .fold(f64::INFINITY, f64::min);
                let ref_saddle = l_min.max(r_min).max(1e-15);
                let local_prom = (sim.z_mag[peak_idx] - ref_saddle) / ref_saddle;

                if (base_prom >= 0.03 || local_prom >= 0.04) && sim.freqs_hz[peak_idx] <= fmax_cut {
                    if let Some(&prev) = peak_indices.last() {
                        if peak_idx - prev < 6 {
                            if sim.z_mag[peak_idx] > sim.z_mag[prev] {
                                mtt5[prev] = 0.0;
                                peak_indices.pop();
                                mtt5[peak_idx] = 1.0;
                                peak_indices.push(peak_idx);
                            }
                        } else {
                            mtt5[peak_idx] = 1.0;
                            peak_indices.push(peak_idx);
                        }
                    } else {
                        mtt5[peak_idx] = 1.0;
                        peak_indices.push(peak_idx);
                    }
                }
            }
            i = j + 1;
        } else {
            i += 1;
        }
    }

    let peak_freqs: Vec<f64> = peak_indices.iter().map(|&idx| sim.freqs_hz[idx]).collect();

    let mut mtt6 = vec![0.0_f64; n];
    for k in 1..n {
        let h1 = 0.636 * mtt5[k];
        let h3 = if k >= 74 { 0.212 * mtt5[k - 74] } else { 0.0 };
        let h5 = if k >= 105 { 0.127 * mtt5[k - 105] } else { 0.0 };
        mtt6[k] = h1 + h3 + h5;
    }

    let mut noise_mtt = 0.0_f64;
    for k in 0..n {
        if sim.freqs_hz[k] <= fmax_cut {
            noise_mtt += sim.z_mag[k] * mtt6[k].abs() * delta_current_a;
        }
    }

    let pass_mtt = noise_mtt <= spec_max_wf_v;
    (noise_mtt, pass_mtt, peak_freqs)
}

pub fn compute_rogue_waves(
    sim: &SimulationResult,
    delta_current_a: f64,
    spec_max_wf_v: f64,
) -> RogueWaveResult {
    let t0 = Instant::now();
    let (noise_mtt_v, pass_mtt, mtt_peak_freqs_hz) =
        compute_mtt(sim, delta_current_a, spec_max_wf_v);

    let fmax_rpt = sim.fmax_hz.clamp(F_START_HZ * 2.0, F_STOP_HZ);
    let n_lin = ((fmax_rpt / 100.0).round() as usize).clamp(1024, 3_000_000);
    let m_fft = 2 * n_lin;

    let log_f0 = F_START_HZ.ln();
    let log_step = (F_STOP_HZ / F_START_HZ).ln() / (N_LOG_POINTS - 1) as f64;
    let df = (fmax_rpt - F_START_HZ) / (n_lin - 1) as f64;

    let z_pos: Vec<Complex<f64>> = (0..n_lin)
        .into_par_iter()
        .map(|k| {
            let f = F_START_HZ + (k as f64) * df;
            let pos = ((f.ln() - log_f0) / log_step).clamp(0.0, (N_LOG_POINTS - 1) as f64);
            let i0 = (pos.floor() as usize).min(N_LOG_POINTS - 2);
            let frac = pos - i0 as f64;
            let z0: Complex64 = sim.z_pdn[i0];
            let z1: Complex64 = sim.z_pdn[i0 + 1];
            let z = z0 * (1.0 - frac) + z1 * frac;
            Complex::new(z.re, z.im)
        })
        .collect();

    let mut z_ds = vec![Complex::new(0.0_f64, 0.0_f64); m_fft];
    z_ds[0] = Complex::new(z_pos[0].re, 0.0);
    for k in 1..n_lin {
        let val = z_pos[k - 1];
        z_ds[k] = val;
        z_ds[m_fft - k] = val.conj();
    }
    z_ds[n_lin] = Complex::new(z_pos[n_lin - 1].re, 0.0);
    drop(z_pos);

    let mut planner = FftPlanner::<f64>::new();
    let fft_inv = planner.plan_fft_inverse(m_fft);
    let fft_fwd = planner.plan_fft_forward(m_fft);
    let scratch_len = fft_inv
        .get_inplace_scratch_len()
        .max(fft_fwd.get_inplace_scratch_len());
    let mut scratch = vec![Complex::new(0.0, 0.0); scratch_len];

    let mut work = z_ds.clone();
    fft_inv.process_with_scratch(&mut work, &mut scratch);

    let inv_m = 1.0 / (m_fft as f64);
    let mut step = Vec::with_capacity(n_lin);
    let mut acc = 0.0_f64;
    for k in 0..n_lin {
        acc += work[k].re * inv_m;
        step.push(acc);
    }

    let mut r = Vec::with_capacity(n_lin);
    for k in 0..n_lin {
        let prev_s = if k == 0 {
            (step[0] + step[0] + step[1]) / 3.0
        } else {
            let s0 = step[k.saturating_sub(2)];
            let s1 = step[k - 1];
            let s2 = step[k];
            (s0 + s1 + s2) / 3.0
        };
        let curr_s = {
            let s0 = step[k.saturating_sub(1)];
            let s1 = step[k];
            let s2 = step[(k + 1).min(n_lin - 1)];
            (s0 + s1 + s2) / 3.0
        };
        let slope = curr_s - prev_s;
        r.push(if slope >= 0.0 { 1.0_f64 } else { 0.0_f64 });
    }
    drop(step);

    r.reverse();

    for k in 0..n_lin {
        let v = Complex::new(r[k], 0.0);
        work[k] = v;
        work[n_lin + k] = v;
    }
    drop(r);

    fft_fwd.process_with_scratch(&mut work, &mut scratch);

    work.par_iter_mut()
        .zip(z_ds.par_iter())
        .for_each(|(w, &z)| {
            *w = (*w) * z * delta_current_a;
        });
    drop(z_ds);

    fft_inv.process_with_scratch(&mut work, &mut scratch);

    let (min_v, max_v) = work
        .par_iter()
        .map(|c| c.re * inv_m)
        .fold(
            || (f64::INFINITY, f64::NEG_INFINITY),
            |(mn, mx), v| (mn.min(v), mx.max(v)),
        )
        .reduce(
            || (f64::INFINITY, f64::NEG_INFINITY),
            |(mn1, mx1), (mn2, mx2)| (mn1.min(mn2), mx1.max(mx2)),
        );

    let noise_rpt_v = (max_v - min_v).max(0.0);
    let pass_rpt = noise_rpt_v <= spec_max_wf_v;
    let worst_noise_v = noise_mtt_v.max(noise_rpt_v);
    let pass_all = sim.pass_z && pass_mtt && pass_rpt;
    let rpt_elapsed_secs = t0.elapsed().as_secs_f64();

    RogueWaveResult {
        noise_mtt_v,
        pass_mtt,
        noise_rpt_v,
        pass_rpt,
        worst_noise_v,
        pass_all,
        rpt_elapsed_secs,
        rpt_points: n_lin,
        mtt_peak_freqs_hz,
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "rogue.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 7. src/opt.rs (DE + Pairwise Polish: sum(MLCC) == ASIC Power Pins; Bulk free)
# -----------------------------------------------------------------------------
@'
use crate::model::PdnParams;
use crate::rogue::compute_mtt;
use crate::solver::{build_log_freqs, solve_pdn_ac, SimulationResult};
use crate::spar::VrmS2pModel;
use rayon::prelude::*;

const MAX_BULK_PER_BANK: usize = 500;

pub struct OptimizationResult {
    pub best_qtys: Vec<usize>,
    pub best_sim: SimulationResult,
}

#[derive(Clone, Copy)]
struct Rng64(u64);
impl Rng64 {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    fn next_f64(&mut self) -> f64 {
        (self.next_u64() >> 11) as f64 / ((1u64 << 53) as f64)
    }
    fn gen_range(&mut self, lo: usize, hi_incl: usize) -> usize {
        if hi_incl <= lo {
            return lo;
        }
        lo + (self.next_u64() as usize) % (hi_incl - lo + 1)
    }
}

/// Bulk banks (0..2) are unconstrained (0..=500) and independent of chip pin count.
/// MLCC banks (2..8) are apportioned so their exact sum == asic_pwr_pins.
fn project_qtys(raw: &[f64], asic_pwr_pins: usize) -> Vec<usize> {
    let mut q = vec![0usize; 8];
    for i in 0..2 {
        q[i] = raw[i].round().clamp(0.0, MAX_BULK_PER_BANK as f64) as usize;
    }

    if asic_pwr_pins == 0 {
        return q;
    }

    let weights: Vec<f64> = raw[2..8].iter().map(|&v| v.max(0.0)).collect();
    let sum_w: f64 = weights.iter().sum();

    if sum_w <= 1e-12 {
        let each = asic_pwr_pins / 6;
        let rem = asic_pwr_pins - each * 6;
        for i in 0..6 {
            q[2 + i] = each + if i < rem { 1 } else { 0 };
        }
    } else {
        let scale = (asic_pwr_pins as f64) / sum_w;
        let mut rem = asic_pwr_pins;
        let mut fracs: Vec<(usize, f64)> = Vec::with_capacity(6);
        for i in 0..6 {
            let exact = weights[i] * scale;
            let fl = exact.floor();
            let val = (fl as usize).min(rem);
            q[2 + i] = val;
            rem = rem.saturating_sub(val);
            fracs.push((i, exact - fl));
        }
        fracs.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
        for (idx, _) in fracs.into_iter().take(rem) {
            q[2 + idx] += 1;
        }
    }
    q
}

fn score_candidate(
    qtys: &[usize],
    base: &PdnParams,
    vrm_s2p: Option<&VrmS2pModel>,
    freqs: &[f64],
) -> f64 {
    let mut p = base.clone();
    for (b, &q) in p.banks.iter_mut().zip(qtys.iter()) {
        b.qty = q;
    }
    let sim = solve_pdn_ac(&p, vrm_s2p, freqs);
    let (noise_mtt, pass_mtt, _) = compute_mtt(&sim, p.load_step_a, p.spec_max_wf_volts());

    let mut loss = 0.0_f64;

    if !sim.pass_z {
        let rel_violation = (-sim.z_margin_min_ohms) / sim.z_target_val.max(1e-9);
        loss += 10_000.0 + 5_000.0 * rel_violation;
    } else {
        let rel_margin = sim.z_margin_min_ohms / sim.z_target_val.max(1e-9);
        loss -= 20.0 * rel_margin.min(0.5);
    }

    if !pass_mtt {
        let spec = p.spec_max_wf_volts().max(1e-9);
        loss += 2_000.0 + 1_000.0 * ((noise_mtt - spec) / spec);
    } else {
        loss += 5.0 * (noise_mtt / p.spec_max_wf_volts().max(1e-9));
    }

    if !sim.pass_q {
        loss += 500.0 + 200.0 * (sim.max_q - 2.5);
    }

    loss -= sim.combined_flatness;

    // Gentle penalty on bulk count (MLCC total is already fixed == asic_pwr_pins)
    let total_bulk = qtys[0] + qtys[1];
    loss += 0.05 * total_bulk as f64;

    loss
}

pub fn optimize_quantities(
    base_params: &PdnParams,
    vrm_s2p: Option<&VrmS2pModel>,
) -> OptimizationResult {
    let freqs = build_log_freqs();
    let pop_size = 52usize;
    let generations = 130usize;
    let target_mlcc = base_params.asic_pwr_pins;
    let mut rng = Rng64(0x9E37_79B9_7F4A_7C15);

    let mut pop: Vec<[f64; 8]> = Vec::with_capacity(pop_size);
    let mut seed0 = [0.0; 8];
    for (i, b) in base_params.banks.iter().enumerate() {
        seed0[i] = b.qty as f64;
    }
    pop.push(seed0);

    let m_unit = (target_mlcc as f64).max(1.0);
    pop.push([16.0, 0.0, 0.10 * m_unit, 0.15 * m_unit, 0.25 * m_unit, 0.25 * m_unit, 0.15 * m_unit, 0.10 * m_unit]);
    pop.push([10.0, 8.0, 0.05 * m_unit, 0.15 * m_unit, 0.20 * m_unit, 0.25 * m_unit, 0.20 * m_unit, 0.15 * m_unit]);
    pop.push([20.0, 0.0, 0.20 * m_unit, 0.20 * m_unit, 0.20 * m_unit, 0.20 * m_unit, 0.10 * m_unit, 0.10 * m_unit]);

    while pop.len() < pop_size {
        let mut ind = [0.0; 8];
        ind[0] = rng.next_f64() * 60.0;
        ind[1] = rng.next_f64() * 60.0;
        for i in 2..8 {
            ind[i] = rng.next_f64() * m_unit;
        }
        pop.push(ind);
    }

    let mut fitness: Vec<f64> = pop
        .par_iter()
        .map(|ind| {
            let q = project_qtys(ind, target_mlcc);
            score_candidate(&q, base_params, vrm_s2p, &freqs)
        })
        .collect();

    let f_weight = 0.75_f64;
    let cr = 0.85_f64;

    for _gen in 0..generations {
        let mut trials: Vec<[f64; 8]> = Vec::with_capacity(pop_size);
        for i in 0..pop_size {
            let mut r1 = rng.gen_range(0, pop_size - 1);
            while r1 == i {
                r1 = rng.gen_range(0, pop_size - 1);
            }
            let mut r2 = rng.gen_range(0, pop_size - 1);
            while r2 == i || r2 == r1 {
                r2 = rng.gen_range(0, pop_size - 1);
            }
            let mut r3 = rng.gen_range(0, pop_size - 1);
            while r3 == i || r3 == r1 || r3 == r2 {
                r3 = rng.gen_range(0, pop_size - 1);
            }

            let j_rand = rng.gen_range(0, 7);
            let mut trial = pop[i];
            for j in 0..8 {
                if rng.next_f64() < cr || j == j_rand {
                    let v = pop[r1][j] + f_weight * (pop[r2][j] - pop[r3][j]);
                    let ub = if j < 2 {
                        MAX_BULK_PER_BANK as f64
                    } else {
                        m_unit * 2.0
                    };
                    trial[j] = v.clamp(0.0, ub);
                }
            }
            trials.push(trial);
        }

        let trial_fit: Vec<f64> = trials
            .par_iter()
            .map(|ind| {
                let q = project_qtys(ind, target_mlcc);
                score_candidate(&q, base_params, vrm_s2p, &freqs)
            })
            .collect();

        for i in 0..pop_size {
            if trial_fit[i] < fitness[i] {
                fitness[i] = trial_fit[i];
                pop[i] = trials[i];
            }
        }
    }

    let (best_idx, _) = fitness
        .iter()
        .enumerate()
        .min_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal))
        .unwrap();

    let mut best_qtys = project_qtys(&pop[best_idx], target_mlcc);
    let mut best_score = score_candidate(&best_qtys, base_params, vrm_s2p, &freqs);

    // Local integer polish: bulk banks vary freely; MLCC banks swap pairwise to keep sum == target_mlcc
    for _pass in 0..3 {
        let mut improved = false;

        for idx in 0..2 {
            for &step in &[1isize, -1, 5, -5] {
                let nv = best_qtys[idx] as isize + step;
                if nv < 0 || nv as usize > MAX_BULK_PER_BANK {
                    continue;
                }
                let mut cand = best_qtys.clone();
                cand[idx] = nv as usize;
                let s = score_candidate(&cand, base_params, vrm_s2p, &freqs);
                if s < best_score {
                    best_score = s;
                    best_qtys = cand;
                    improved = true;
                }
            }
        }

        for idx in 2..8 {
            for partner in 2..8 {
                if idx == partner {
                    continue;
                }
                for &step in &[1usize, 5, 20] {
                    if best_qtys[partner] < step {
                        continue;
                    }
                    let mut cand = best_qtys.clone();
                    cand[idx] += step;
                    cand[partner] -= step;
                    let s = score_candidate(&cand, base_params, vrm_s2p, &freqs);
                    if s < best_score {
                        best_score = s;
                        best_qtys = cand;
                        improved = true;
                    }
                }
            }
        }

        if !improved {
            break;
        }
    }

    let mut final_p = base_params.clone();
    for (b, &q) in final_p.banks.iter_mut().zip(best_qtys.iter()) {
        b.qty = q;
    }
    let best_sim = solve_pdn_ac(&final_p, vrm_s2p, &freqs);

    OptimizationResult {
        best_qtys,
        best_sim,
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "opt.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 8. src/tolerance.rs (+/-20% C & ESR Boundary-Corner Tolerance Contour)
# -----------------------------------------------------------------------------
@'
use crate::model::PdnParams;
use crate::rogue::{compute_rogue_waves, RogueWaveResult};
use crate::solver::{
    build_log_freqs, compute_flatness, compute_z_margins, solve_pdn_ac, SimulationResult,
};
use crate::spar::VrmS2pModel;
use num_complex::Complex64;
use rayon::prelude::*;
use std::time::Instant;

pub const TOL_FRAC: f64 = 0.20;

#[derive(Clone)]
pub struct ToleranceResult {
    pub contour_sim: SimulationResult,
    pub contour_rogue: RogueWaveResult,
    pub sample_curves: Vec<Vec<f64>>,
    pub num_combinations: usize,
    pub active_bank_count: usize,
    pub elapsed_secs: f64,
}

#[derive(Clone, Copy)]
struct Rng64(u64);
impl Rng64 {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    fn next_bit(&mut self) -> bool {
        (self.next_u64() & 1) == 1
    }
}

pub fn run_tolerance_analysis(
    base_params: &PdnParams,
    vrm_s2p: Option<&VrmS2pModel>,
) -> ToleranceResult {
    let t0 = Instant::now();
    let freqs = build_log_freqs();
    let n_freq = freqs.len();
    let lo = 1.0 - TOL_FRAC;
    let hi = 1.0 + TOL_FRAC;

    let active_indices: Vec<usize> = base_params
        .banks
        .iter()
        .enumerate()
        .filter(|(_, b)| b.qty > 0)
        .map(|(idx, _)| idx)
        .collect();
    let m = active_indices.len();

    if m == 0 {
        let sim = solve_pdn_ac(base_params, vrm_s2p, &freqs);
        let rw = compute_rogue_waves(&sim, base_params.load_step_a, base_params.spec_max_wf_volts());
        return ToleranceResult {
            contour_sim: sim,
            contour_rogue: rw,
            sample_curves: Vec::new(),
            num_combinations: 1,
            active_bank_count: 0,
            elapsed_secs: t0.elapsed().as_secs_f64(),
        };
    }

    let mut combos: Vec<Vec<(f64, f64)>> = Vec::new();
    let mut rng = Rng64(0xA5A5_5A5A_1357_2468);

    if m <= 5 {
        let total_corners = 1usize << (2 * m);
        combos.reserve(total_corners);
        for mask in 0..total_corners {
            let mut row = Vec::with_capacity(m);
            for k in 0..m {
                let c_scale = if (mask & (1usize << (2 * k))) != 0 { hi } else { lo };
                let r_scale = if (mask & (1usize << (2 * k + 1))) != 0 { hi } else { lo };
                row.push((c_scale, r_scale));
            }
            combos.push(row);
        }
    } else {
        let c_corners = 1usize << m;
        combos.reserve(4 * c_corners + 2048);
        for mask in 0..c_corners {
            for r_mode in 0..4 {
                let mut row = Vec::with_capacity(m);
                for k in 0..m {
                    let c_scale = if (mask & (1usize << k)) != 0 { hi } else { lo };
                    let r_scale = match r_mode {
                        0 => lo,
                        1 => hi,
                        2 => if k % 2 == 0 { lo } else { hi },
                        _ => if k % 2 == 0 { hi } else { lo },
                    };
                    row.push((c_scale, r_scale));
                }
                combos.push(row);
            }
        }
        for _ in 0..2048 {
            let mut row = Vec::with_capacity(m);
            for _ in 0..m {
                let c_scale = if rng.next_bit() { hi } else { lo };
                let r_scale = if rng.next_bit() { hi } else { lo };
                row.push((c_scale, r_scale));
            }
            combos.push(row);
        }
    }

    let num_combinations = combos.len();

    let results: Vec<(Vec<Complex64>, Vec<f64>)> = combos
        .par_iter()
        .map(|scales| {
            let mut p = base_params.clone();
            for (&bank_idx, &(cs, rs)) in active_indices.iter().zip(scales.iter()) {
                p.banks[bank_idx].c_farads *= cs;
                p.banks[bank_idx].esr_ohms *= rs;
            }
            let s = solve_pdn_ac(&p, vrm_s2p, &freqs);
            (s.z_pdn, s.z_mag)
        })
        .collect();

    let mut tol_mag = vec![0.0_f64; n_freq];
    let mut tol_pdn = vec![Complex64::new(0.0, 0.0); n_freq];

    for (z_c, z_m) in &results {
        for i in 0..n_freq {
            if z_m[i] > tol_mag[i] {
                tol_mag[i] = z_m[i];
                tol_pdn[i] = z_c[i];
            }
        }
    }

    let max_samples = 80usize;
    let stride = (results.len() / max_samples).max(1);
    let sample_curves: Vec<Vec<f64>> = results
        .iter()
        .step_by(stride)
        .take(max_samples)
        .map(|(_, m_vec)| m_vec.clone())
        .collect();

    let z_target_val = base_params.effective_z_target();
    let fmax_hz = base_params.effective_fmax_hz();
    let (z_margin_min_ohms, z_margin_freq_hz, pass_z) =
        compute_z_margins(&freqs, &tol_mag, z_target_val, fmax_hz);
    let (combined_flatness, int_zdev_rel, int_pr_pk, int_sr_pk) =
        compute_flatness(&freqs, &tol_pdn, &tol_mag, fmax_hz);

    let mut worst_q = 0.0_f64;
    let active_banks: Vec<&crate::model::CapBank> =
        base_params.banks.iter().filter(|b| b.qty > 0).collect();
    let mut total_bulk_min = 0.0_f64;
    let mut total_mlcc_min = 0.0_f64;
    let mut total_bulk_qty = 0usize;
    let mut total_mlcc_qty = 0usize;
    for b in &active_banks {
        let c_min = (b.c_farads * lo) * (b.qty as f64);
        if b.is_bulk {
            total_bulk_min += c_min;
            total_bulk_qty += b.qty;
        } else {
            total_mlcc_min += c_min;
            total_mlcc_qty += b.qty;
        }
    }
    for w in active_banks.windows(2) {
        let b1 = w[0];
        let b2 = w[1];
        let n1 = b1.qty as f64;
        let n2 = b2.qty as f64;
        let l1 = (b1.esl_henries + b1.lmount_henries) / n1;
        let c2_min = (b2.c_farads * lo) * n2;
        let r_sum_min = ((b1.esr_ohms * lo) / n1 + (b2.esr_ohms * lo) / n2).max(1e-12);
        let q = (l1 / c2_min.max(1e-18)).sqrt() / r_sum_min;
        if q > worst_q {
            worst_q = q;
        }
    }

    let contour_sim = SimulationResult {
        freqs_hz: freqs,
        z_pdn: tol_pdn,
        z_mag: tol_mag,
        z_target_val,
        fmax_hz,
        z_margin_min_ohms,
        z_margin_freq_hz,
        pass_z,
        max_q: worst_q,
        pass_q: worst_q <= 2.5,
        bank_q_pairs: Vec::new(),
        combined_flatness,
        int_zdev_rel,
        int_pr_pk,
        int_sr_pk,
        total_cap_farads: total_bulk_min + total_mlcc_min,
        total_bulk_cap_farads: total_bulk_min,
        total_mlcc_cap_farads: total_mlcc_min,
        total_bulk_qty,
        total_mlcc_qty,
    };

    let contour_rogue = compute_rogue_waves(
        &contour_sim,
        base_params.load_step_a,
        base_params.spec_max_wf_volts(),
    );

    ToleranceResult {
        contour_sim,
        contour_rogue,
        sample_curves,
        num_combinations,
        active_bank_count: m,
        elapsed_secs: t0.elapsed().as_secs_f64(),
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "tolerance.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 9. src/lmount.rs (3D Quasi-Static PEEC Partial Inductance Matrix Solver)
# -----------------------------------------------------------------------------
@'
use std::f64::consts::PI;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum ViaPattern {
    OppositeEnds,
    SideAlternating,
    ViaInPadOpposite,
    InlineAlternating,
}

impl ViaPattern {
    pub fn label(self) -> &'static str {
        match self {
            ViaPattern::OppositeEnds => "Opposite Ends (Dogbone)",
            ViaPattern::ViaInPadOpposite => "Via-in-Pad (Opposite Ends)",
            ViaPattern::SideAlternating => "Side-by-Side Alternating (N-S-N-S)",
            ViaPattern::InlineAlternating => "Inline Alternating (P-G-P-G)",
        }
    }
}

#[derive(Clone)]
pub struct ViaPoint {
    pub x_m: f64,
    pub y_m: f64,
    pub z_end_m: f64,
    pub is_pwr: bool,
}

#[derive(Clone)]
pub struct LmountEstimate {
    pub total_h: f64,
    pub l_vias_h: f64,
    pub l_escape_h: f64,
    pub l_cavity_h: f64,
    pub vias: Vec<ViaPoint>,
    pub pad_span_m: f64,
    pub z_pwr_m: f64,
    pub z_gnd_m: f64,
}

#[derive(Clone)]
pub struct LmountConfig {
    pub z_pwr_mm: f64,
    pub z_gnd_mm: f64,
    pub drill_mm: f64,
    pub vias_per_pad: usize,
    pub pattern: ViaPattern,
    pub pg_pitch_mm: f64,
    pub same_pitch_mm: f64,
    pub escape_len_mm: f64,
    pub trace_w_mm: f64,
    pub pad_span_mm: f64,
}

impl Default for LmountConfig {
    fn default() -> Self {
        Self {
            z_pwr_mm: 0.20,
            z_gnd_mm: 0.35,
            drill_mm: 0.25,
            vias_per_pad: 1,
            pattern: ViaPattern::OppositeEnds,
            pg_pitch_mm: 1.50,
            same_pitch_mm: 0.65,
            escape_len_mm: 0.40,
            trace_w_mm: 0.35,
            pad_span_mm: 1.50,
        }
    }
}

fn neumann_g(u: f64, s: f64) -> f64 {
    let s_safe = s.max(1e-9);
    u * (u / s_safe).asinh() - (u * u + s_safe * s_safe).sqrt()
}

fn mutual_parallel_filaments(a: f64, b: f64, c: f64, d: f64, s: f64) -> f64 {
    const MU0_OVER_4PI: f64 = 1e-7;
    MU0_OVER_4PI * (neumann_g(b - c, s) + neumann_g(a - d, s) - neumann_g(b - d, s) - neumann_g(a - c, s))
}

fn self_cyl_via(h: f64, r: f64) -> f64 {
    const MU0_OVER_2PI: f64 = 2e-7;
    let h_s = h.max(1e-9);
    let r_s = r.max(1e-9);
    let d_h = (h_s * h_s + r_s * r_s).sqrt();
    MU0_OVER_2PI * (h_s * ((h_s + d_h) / r_s).ln() - d_h + r_s + 0.25 * h_s)
}

fn solve_linear_system(mut a: Vec<Vec<f64>>, mut b: Vec<f64>) -> Option<Vec<f64>> {
    let n = b.len();
    for i in 0..n {
        let mut max_row = i;
        let mut max_val = a[i][i].abs();
        for r in (i + 1)..n {
            if a[r][i].abs() > max_val {
                max_val = a[r][i].abs();
                max_row = r;
            }
        }
        if max_val < 1e-24 {
            return None;
        }
        a.swap(i, max_row);
        b.swap(i, max_row);

        let pivot = a[i][i];
        for r in (i + 1)..n {
            let factor = a[r][i] / pivot;
            if factor == 0.0 {
                continue;
            }
            for c in i..n {
                a[r][c] -= factor * a[i][c];
            }
            b[r] -= factor * b[i];
        }
    }

    let mut x = vec![0.0_f64; n];
    for i in (0..n).rev() {
        let mut sum = b[i];
        for c in (i + 1)..n {
            sum -= a[i][c] * x[c];
        }
        x[i] = sum / a[i][i];
    }
    Some(x)
}

pub fn estimate_lmount(cfg: &LmountConfig) -> LmountEstimate {
    let z_p = (cfg.z_pwr_mm.max(0.02)) * 1e-3;
    let z_g = (cfg.z_gnd_mm.max(0.02)) * 1e-3;
    let r_via = (cfg.drill_mm.max(0.05) * 0.5) * 1e-3;
    let n_per_pad = cfg.vias_per_pad.clamp(1, 8);
    let pg_pitch = cfg.pg_pitch_mm.max(cfg.drill_mm + 0.1) * 1e-3;
    let same_pitch = cfg.same_pitch_mm.max(cfg.drill_mm + 0.1) * 1e-3;
    let pad_span = cfg.pad_span_mm.max(0.3) * 1e-3;
    let trace_w = cfg.trace_w_mm.max(0.05) * 1e-3;
    let trace_t = 0.035e-3;

    let mut vias = Vec::with_capacity(2 * n_per_pad);
    let half_span = 0.5 * pg_pitch;

    match cfg.pattern {
        ViaPattern::OppositeEnds | ViaPattern::ViaInPadOpposite => {
            let y_span = (n_per_pad as f64 - 1.0) * same_pitch;
            for k in 0..n_per_pad {
                let y = -0.5 * y_span + (k as f64) * same_pitch;
                vias.push(ViaPoint { x_m: -half_span, y_m: y, z_end_m: z_p, is_pwr: true });
                vias.push(ViaPoint { x_m: half_span, y_m: y, z_end_m: z_g, is_pwr: false });
            }
        }
        ViaPattern::SideAlternating => {
            let x_span = (n_per_pad as f64 - 1.0) * same_pitch;
            for k in 0..n_per_pad {
                let x = -0.5 * x_span + (k as f64) * same_pitch;
                let top_is_pwr = k % 2 == 0;
                vias.push(ViaPoint {
                    x_m: x,
                    y_m: half_span,
                    z_end_m: if top_is_pwr { z_p } else { z_g },
                    is_pwr: top_is_pwr,
                });
                vias.push(ViaPoint {
                    x_m: x,
                    y_m: -half_span,
                    z_end_m: if !top_is_pwr { z_p } else { z_g },
                    is_pwr: !top_is_pwr,
                });
            }
        }
        ViaPattern::InlineAlternating => {
            let total = 2 * n_per_pad;
            let step = pg_pitch;
            let span = (total as f64 - 1.0) * step;
            for k in 0..total {
                let x = -0.5 * span + (k as f64) * step;
                let is_pwr = k % 2 == 0;
                vias.push(ViaPoint {
                    x_m: x,
                    y_m: 0.0,
                    z_end_m: if is_pwr { z_p } else { z_g },
                    is_pwr,
                });
            }
        }
    }

    let m = vias.len();
    let dim = m + 2;
    let mut mat = vec![vec![0.0_f64; dim]; dim];
    let mut rhs = vec![0.0_f64; dim];

    for i in 0..m {
        for j in 0..m {
            let sign_i = if vias[i].is_pwr { 1.0 } else { -1.0 };
            let sign_j = if vias[j].is_pwr { 1.0 } else { -1.0 };
            let l_ij = if i == j {
                self_cyl_via(vias[i].z_end_m, r_via)
            } else {
                let dx = vias[i].x_m - vias[j].x_m;
                let dy = vias[i].y_m - vias[j].y_m;
                let dist = (dx * dx + dy * dy).sqrt().max(2.0 * r_via);
                mutual_parallel_filaments(0.0, vias[i].z_end_m, 0.0, vias[j].z_end_m, dist)
            };
            mat[i][j] = sign_i * sign_j * l_ij;
        }
        if vias[i].is_pwr {
            mat[i][m] = -1.0;
            mat[m][i] = 1.0;
        } else {
            mat[i][m + 1] = -1.0;
            mat[m + 1][i] = 1.0;
        }
    }
    rhs[m] = 1.0;
    rhs[m + 1] = 1.0;

    let l_vias_h = if let Some(sol) = solve_linear_system(mat, rhs) {
        (sol[m] + sol[m + 1]).max(1e-12)
    } else {
        1e-10
    };

    let z_ref = z_p.min(z_g);
    let eff_esc = match cfg.pattern {
        ViaPattern::ViaInPadOpposite => 0.0,
        _ => cfg.escape_len_mm.max(0.0) * 1e-3,
    };
    let total_horiz_len = match cfg.pattern {
        ViaPattern::OppositeEnds => (pad_span + 2.0 * eff_esc).max(0.2e-3),
        ViaPattern::ViaInPadOpposite => pad_span.max(0.2e-3),
        ViaPattern::SideAlternating | ViaPattern::InlineAlternating => (0.5 * pad_span + eff_esc).max(0.15e-3),
    };
    let gmd_rect = (0.2235 * (trace_w + trace_t)).max(1e-6);
    let l_single_trace = (self_cyl_via(total_horiz_len, gmd_rect)
        - mutual_parallel_filaments(0.0, total_horiz_len, 0.0, total_horiz_len, 2.0 * z_ref))
    .max(0.0);
    let l_escape_h = match cfg.pattern {
        ViaPattern::OppositeEnds | ViaPattern::ViaInPadOpposite => l_single_trace,
        ViaPattern::SideAlternating | ViaPattern::InlineAlternating => {
            l_single_trace / (n_per_pad as f64).sqrt()
        }
    };

    let dz = (z_p - z_g).abs();
    let l_cavity_h = if dz > 1e-6 {
        let mut s_min = f64::INFINITY;
        for vp in &vias {
            if !vp.is_pwr { continue; }
            for vg in &vias {
                if vg.is_pwr { continue; }
                let d = ((vp.x_m - vg.x_m).powi(2) + (vp.y_m - vg.y_m).powi(2)).sqrt();
                if d < s_min {
                    s_min = d;
                }
            }
        }
        let s_eff = s_min.max(2.0 * r_via);
        let pair_count = (n_per_pad as f64).max(1.0);
        ((2e-7 * dz * (s_eff / r_via).ln()) / pair_count).max(0.0)
    } else {
        0.0
    };

    let total_h = (l_vias_h + l_escape_h + l_cavity_h).max(1e-12);
    let _ = PI;

    LmountEstimate {
        total_h,
        l_vias_h,
        l_escape_h,
        l_cavity_h,
        vias,
        pad_span_m: pad_span,
        z_pwr_m: z_p,
        z_gnd_m: z_g,
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "lmount.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 10. src/derating.rs (DC Bias & Temperature Derating from User's Curve-Fit Sheet)
# -----------------------------------------------------------------------------
@'
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum CapDielectric {
    X5R,
    X7R,
    Tant,
    Poly,
}

impl CapDielectric {
    pub fn label(self) -> &'static str {
        match self {
            CapDielectric::X5R => "X5R",
            CapDielectric::X7R => "X7R",
            CapDielectric::Tant => "TANT",
            CapDielectric::Poly => "POLY",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum CapPackage {
    S0201,
    S0402,
    S0603,
    S0805,
    S1206,
    Bulk,
}

impl CapPackage {
    pub fn label(self) -> &'static str {
        match self {
            CapPackage::S0201 => "0201",
            CapPackage::S0402 => "0402",
            CapPackage::S0603 => "0603",
            CapPackage::S0805 => "0805",
            CapPackage::S1206 => "1206",
            CapPackage::Bulk => "Bulk",
        }
    }

    pub fn size_factor(self) -> f64 {
        match self {
            CapPackage::S0201 => 0.5,
            CapPackage::S0402 => 1.0,
            CapPackage::S0603 => 2.0,
            CapPackage::S0805 => 4.0,
            CapPackage::S1206 => 8.0,
            CapPackage::Bulk => 0.0,
        }
    }
}

#[derive(Clone)]
pub struct DeratingConfig {
    pub cap_type: CapDielectric,
    pub package: CapPackage,
    pub nominal_c_farads: f64,
    pub v_rated: f64,
    pub v_rail: f64,
    pub board_temp_c: f64,
    pub add_derating_pct: f64,
}

impl Default for DeratingConfig {
    fn default() -> Self {
        Self {
            cap_type: CapDielectric::X7R,
            package: CapPackage::S0603,
            nominal_c_farads: 10e-6,
            v_rated: 6.3,
            v_rail: 1.8,
            board_temp_c: 65.0,
            add_derating_pct: 60.0,
        }
    }
}

#[derive(Clone)]
pub struct DeratingResult {
    pub t2_c: f64,
    pub capsize: f64,
    pub derated_v_rating: f64,
    pub stress_pct: f64,
    pub pass_voltage: bool,
    pub derated_c_farads: f64,
    pub retention_pct: f64,
}

pub fn compute_derating(cfg: &DeratingConfig) -> DeratingResult {
    let t2_c = match cfg.cap_type {
        CapDielectric::X5R => 85.0,
        CapDielectric::X7R => 125.0,
        CapDielectric::Tant | CapDielectric::Poly => 105.0,
    };

    let type_offset = match cfg.cap_type {
        CapDielectric::Tant | CapDielectric::Poly => 20.0,
        CapDielectric::X5R | CapDielectric::X7R => 0.0,
    };
    let capsize = (cfg.package.size_factor() + type_offset).max(0.5);

    let v_rated = cfg.v_rated.max(0.1);
    let v_rail = cfg.v_rail.max(0.0);
    let add_derate = cfg.add_derating_pct.clamp(1.0, 100.0) / 100.0;

    let knee_temp = t2_c - 40.0;
    let temp_term = if cfg.board_temp_c < knee_temp {
        0.0
    } else {
        (cfg.board_temp_c - knee_temp) / 40.0
    };
    let derated_v_rating = (add_derate * v_rated * (1.0 - 0.3 * temp_term)).max(0.01);
    let stress_pct = 100.0 * v_rail / derated_v_rating;
    let pass_voltage = v_rail <= derated_v_rating;

    let c_uf = (cfg.nominal_c_farads * 1e6).max(1e-6);
    let density = (c_uf / (capsize * capsize)).max(1e-9);
    let inner = (1.0 / 550.0) * (1.0 / density).powf(0.2) * t2_c;
    let factor = (1.0 - (1.0 - inner) * (v_rail / v_rated)).clamp(0.05, 1.0);
    let derated_c_farads = (c_uf * factor) * 1e-6;
    let retention_pct = factor * 100.0;

    DeratingResult {
        t2_c,
        capsize,
        derated_v_rating,
        stress_pct,
        pass_voltage,
        derated_c_farads,
        retention_pct,
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "derating.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 11. src/ui.rs
# -----------------------------------------------------------------------------
@'
use crate::derating::{compute_derating, CapDielectric, CapPackage, DeratingConfig, DeratingResult};
use crate::lmount::{estimate_lmount, LmountConfig, LmountEstimate, ViaPattern};
use crate::model::{
    format_freq_short, format_si, parse_eng_value, CapBankInputs, PdnParams, TargetMode,
    ThemeChoice, VrmMode,
};
use crate::opt::{optimize_quantities, OptimizationResult};
use crate::rogue::{compute_rogue_waves, RogueWaveResult};
use crate::solver::{build_log_freqs, solve_pdn_ac, SimulationResult, F_START_HZ, F_STOP_HZ};
use crate::spar::VrmS2pModel;
use crate::tolerance::{run_tolerance_analysis, ToleranceResult};
use eframe::egui::{self, Color32, FontId, Pos2, Rect, RichText, Sense, Stroke, Vec2};
use std::path::PathBuf;
use std::sync::mpsc::{self, Receiver};
use std::time::Duration;

pub fn detect_windows_light_theme() -> bool {
    use winreg::enums::HKEY_CURRENT_USER;
    use winreg::RegKey;
    if let Ok(hkcu) = RegKey::predef(HKEY_CURRENT_USER)
        .open_subkey("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize")
    {
        if let Ok(val) = hkcu.get_value::<u32, _>("AppsUseLightTheme") {
            return val != 0;
        }
    }
    true
}

#[derive(Clone, Copy)]
struct Palette {
    is_light: bool,
    bg_app: Color32,
    bg_panel: Color32,
    bg_input: Color32,
    bg_plot: Color32,
    text_main: Color32,
    text_muted: Color32,
    border: Color32,
    divider: Color32,
    wire: Color32,
    accent: Color32,
    grid_major: Color32,
    grid_minor: Color32,
    curve_pdn: Color32,
    curve_orig: Color32,
    curve_target: Color32,
    curve_tol: Color32,
    curve_tol_cloud: Color32,
    pass_color: Color32,
    fail_color: Color32,
}

impl Palette {
    fn for_theme(is_light: bool) -> Self {
        if is_light {
            Self {
                is_light: true,
                bg_app: Color32::from_rgb(240, 242, 246),
                bg_panel: Color32::from_rgb(255, 255, 255),
                bg_input: Color32::from_rgb(249, 250, 252),
                bg_plot: Color32::from_rgb(255, 255, 255),
                text_main: Color32::from_rgb(0, 0, 0),
                text_muted: Color32::from_rgb(35, 35, 42),
                border: Color32::from_rgb(75, 82, 95),
                divider: Color32::from_rgb(55, 62, 74),
                wire: Color32::from_rgb(15, 15, 20),
                accent: Color32::from_rgb(0, 90, 180),
                grid_major: Color32::from_rgb(130, 138, 152),
                grid_minor: Color32::from_rgb(218, 222, 230),
                curve_pdn: Color32::from_rgb(0, 82, 204),
                curve_orig: Color32::from_rgb(210, 110, 0),
                curve_target: Color32::from_rgb(210, 25, 25),
                curve_tol: Color32::from_rgb(165, 30, 185),
                curve_tol_cloud: Color32::from_rgba_unmultiplied(150, 90, 185, 45),
                pass_color: Color32::from_rgb(10, 130, 45),
                fail_color: Color32::from_rgb(195, 20, 20),
            }
        } else {
            Self {
                is_light: false,
                bg_app: Color32::from_rgb(24, 26, 31),
                bg_panel: Color32::from_rgb(34, 37, 44),
                bg_input: Color32::from_rgb(20, 22, 27),
                bg_plot: Color32::from_rgb(20, 22, 26),
                text_main: Color32::from_rgb(230, 233, 238),
                text_muted: Color32::from_rgb(195, 200, 210),
                border: Color32::from_rgb(135, 143, 158),
                divider: Color32::from_rgb(160, 168, 182),
                wire: Color32::from_rgb(220, 225, 232),
                accent: Color32::from_rgb(80, 180, 255),
                grid_major: Color32::from_rgb(105, 112, 126),
                grid_minor: Color32::from_rgb(48, 52, 62),
                curve_pdn: Color32::from_rgb(75, 180, 255),
                curve_orig: Color32::from_rgb(255, 175, 65),
                curve_target: Color32::from_rgb(255, 85, 85),
                curve_tol: Color32::from_rgb(230, 110, 255),
                curve_tol_cloud: Color32::from_rgba_unmultiplied(195, 110, 235, 40),
                pass_color: Color32::from_rgb(75, 215, 115),
                fail_color: Color32::from_rgb(255, 90, 90),
            }
        }
    }
}

struct PlotBounds {
    log_f_min: f64,
    log_f_max: f64,
    log_z_min: f64,
    log_z_max: f64,
}

impl Default for PlotBounds {
    fn default() -> Self {
        Self {
            log_f_min: F_START_HZ.log10(),
            log_f_max: F_STOP_HZ.log10(),
            log_z_min: -5.0,
            log_z_max: 0.0,
        }
    }
}

struct LmountPopupState {
    open: bool,
    cfg: LmountConfig,
    z_pwr_str: String,
    z_gnd_str: String,
    drill_str: String,
    vias_per_pad_str: String,
    pg_pitch_str: String,
    same_pitch_str: String,
    escape_len_str: String,
    trace_w_str: String,
    pad_span_str: String,
    target_bank_idx: usize,
    last_est: LmountEstimate,
}

impl Default for LmountPopupState {
    fn default() -> Self {
        let cfg = LmountConfig::default();
        let last_est = estimate_lmount(&cfg);
        Self {
            open: false,
            z_pwr_str: format!("{:.2}", cfg.z_pwr_mm),
            z_gnd_str: format!("{:.2}", cfg.z_gnd_mm),
            drill_str: format!("{:.2}", cfg.drill_mm),
            vias_per_pad_str: format!("{}", cfg.vias_per_pad),
            pg_pitch_str: format!("{:.2}", cfg.pg_pitch_mm),
            same_pitch_str: format!("{:.2}", cfg.same_pitch_mm),
            escape_len_str: format!("{:.2}", cfg.escape_len_mm),
            trace_w_str: format!("{:.2}", cfg.trace_w_mm),
            pad_span_str: format!("{:.2}", cfg.pad_span_mm),
            target_bank_idx: 2,
            cfg,
            last_est,
        }
    }
}

impl LmountPopupState {
    fn recompute(&mut self) {
        if let Ok(v) = self.z_pwr_str.trim().parse::<f64>() { self.cfg.z_pwr_mm = v.max(0.02); }
        if let Ok(v) = self.z_gnd_str.trim().parse::<f64>() { self.cfg.z_gnd_mm = v.max(0.02); }
        if let Ok(v) = self.drill_str.trim().parse::<f64>() { self.cfg.drill_mm = v.max(0.05); }
        if let Ok(v) = self.vias_per_pad_str.trim().parse::<usize>() { self.cfg.vias_per_pad = v.clamp(1, 8); }
        if let Ok(v) = self.pg_pitch_str.trim().parse::<f64>() { self.cfg.pg_pitch_mm = v.max(0.1); }
        if let Ok(v) = self.same_pitch_str.trim().parse::<f64>() { self.cfg.same_pitch_mm = v.max(0.1); }
        if let Ok(v) = self.escape_len_str.trim().parse::<f64>() { self.cfg.escape_len_mm = v.max(0.0); }
        if let Ok(v) = self.trace_w_str.trim().parse::<f64>() { self.cfg.trace_w_mm = v.max(0.05); }
        if let Ok(v) = self.pad_span_str.trim().parse::<f64>() { self.cfg.pad_span_mm = v.max(0.3); }
        self.last_est = estimate_lmount(&self.cfg);
    }
}

struct DeratingPopupState {
    open: bool,
    cfg: DeratingConfig,
    nom_c_str: String,
    v_rated_str: String,
    v_rail_str: String,
    board_temp_str: String,
    add_derate_str: String,
    target_bank_idx: usize,
    last_res: DeratingResult,
}

impl Default for DeratingPopupState {
    fn default() -> Self {
        let cfg = DeratingConfig::default();
        let last_res = compute_derating(&cfg);
        Self {
            open: false,
            nom_c_str: format_si(cfg.nominal_c_farads),
            v_rated_str: format!("{:.1}", cfg.v_rated),
            v_rail_str: format!("{:.2}", cfg.v_rail),
            board_temp_str: format!("{:.1}", cfg.board_temp_c),
            add_derate_str: format!("{:.0}", cfg.add_derating_pct),
            target_bank_idx: 2,
            cfg,
            last_res,
        }
    }
}

impl DeratingPopupState {
    fn recompute(&mut self) {
        if let Ok(v) = parse_eng_value(&self.nom_c_str) { self.cfg.nominal_c_farads = v.max(1e-15); }
        if let Ok(v) = self.v_rated_str.trim().parse::<f64>() { self.cfg.v_rated = v.max(0.1); }
        if let Ok(v) = self.v_rail_str.trim().parse::<f64>() { self.cfg.v_rail = v.max(0.0); }
        if let Ok(v) = self.board_temp_str.trim().parse::<f64>() { self.cfg.board_temp_c = v; }
        if let Ok(v) = self.add_derate_str.trim().parse::<f64>() { self.cfg.add_derating_pct = v.clamp(1.0, 100.0); }
        self.last_res = compute_derating(&self.cfg);
    }

    fn pull_from_bank(&mut self, bank: &crate::model::CapBank) {
        self.cfg.nominal_c_farads = bank.c_farads;
        self.nom_c_str = format_si(bank.c_farads);
        if bank.is_bulk {
            self.cfg.cap_type = CapDielectric::Poly;
            self.cfg.package = CapPackage::Bulk;
        }
        self.recompute();
    }
}

pub struct PdnApp {
    params: PdnParams,
    theme_choice: ThemeChoice,
    win11_is_light: bool,

    vrm_r_str: String,
    vrm_l_str: String,
    plane_dcr_str: String,
    bank_strs: Vec<CapBankInputs>,
    load_step_str: String,
    delta_v_str: String,
    rise_time_str: String,
    direct_z_str: String,
    direct_fmax_str: String,
    asic_pwr_pins_str: String,

    vrm_s2p: Option<VrmS2pModel>,
    status_msg: String,

    sim: Option<SimulationResult>,
    orig_sim: Option<SimulationResult>,
    rogue: Option<RogueWaveResult>,
    tol: Option<ToleranceResult>,

    plot_bounds: PlotBounds,
    lmount_popup: LmountPopupState,
    derating_popup: DeratingPopupState,

    file_rx: Option<Receiver<Option<PathBuf>>>,
    rpt_rx: Option<Receiver<(RogueWaveResult, Option<RogueWaveResult>)>>,
    opt_rx: Option<Receiver<OptimizationResult>>,
    tol_rx: Option<Receiver<ToleranceResult>>,
}

impl PdnApp {
    pub fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let win11_is_light = detect_windows_light_theme();
        let params = PdnParams::default_zero_qty();
        let bank_strs = params.banks.iter().map(CapBankInputs::from_bank).collect();

        let mut app = Self {
            vrm_r_str: format!("{:.4}", params.vrm_r_ohms),
            vrm_l_str: format_si(params.vrm_l_henries),
            plane_dcr_str: format!("{:.4}", params.plane_dcr_ohms),
            bank_strs,
            load_step_str: format!("{}", params.load_step_a),
            delta_v_str: format!("{}", params.delta_v_mv),
            rise_time_str: format!("{}", params.rise_time_us),
            direct_z_str: format!("{:.6}", params.direct_z_target_ohms),
            direct_fmax_str: format!("{}", params.direct_fmax_mhz),
            asic_pwr_pins_str: format!("{}", params.asic_pwr_pins),
            params,
            theme_choice: ThemeChoice::AutoWin11,
            win11_is_light,
            vrm_s2p: None,
            status_msg: "Ready. Default bank quantities = 0. Enter quantities or click Optimize.".to_string(),
            sim: None,
            orig_sim: None,
            rogue: None,
            tol: None,
            plot_bounds: PlotBounds::default(),
            lmount_popup: LmountPopupState::default(),
            derating_popup: DeratingPopupState::default(),
            file_rx: None,
            rpt_rx: None,
            opt_rx: None,
            tol_rx: None,
        };

        app.apply_egui_theme(&cc.egui_ctx);
        app.run_ac_sim(false, true);
        app
    }

    fn effective_is_light(&self) -> bool {
        match self.theme_choice {
            ThemeChoice::AutoWin11 => self.win11_is_light,
            ThemeChoice::Light => true,
            ThemeChoice::Dark => false,
        }
    }

    fn apply_egui_theme(&self, ctx: &egui::Context) {
        let pal = Palette::for_theme(self.effective_is_light());
        let mut visuals = if pal.is_light {
            egui::Visuals::light()
        } else {
            egui::Visuals::dark()
        };
        visuals.override_text_color = Some(pal.text_main);
        visuals.panel_fill = pal.bg_app;
        visuals.window_fill = pal.bg_panel;
        visuals.window_stroke = Stroke::new(1.5, pal.divider);
        visuals.extreme_bg_color = pal.bg_input;
        visuals.widgets.noninteractive.bg_fill = pal.bg_panel;
        visuals.widgets.noninteractive.bg_stroke = Stroke::new(1.4, pal.divider);
        visuals.widgets.noninteractive.fg_stroke = Stroke::new(1.0, pal.text_main);
        visuals.widgets.inactive.bg_stroke = Stroke::new(1.2, pal.border);
        visuals.widgets.inactive.fg_stroke = Stroke::new(1.0, pal.text_main);
        visuals.widgets.hovered.bg_stroke = Stroke::new(1.5, pal.accent);
        visuals.widgets.hovered.fg_stroke = Stroke::new(1.0, pal.text_main);
        visuals.widgets.active.bg_stroke = Stroke::new(1.8, pal.accent);
        visuals.widgets.active.fg_stroke = Stroke::new(1.0, pal.text_main);
        ctx.set_visuals(visuals);
    }

    fn sync_inputs_to_params(&mut self) -> Result<(), String> {
        self.params.vrm_r_ohms = parse_eng_value(&self.vrm_r_str)?;
        self.params.vrm_l_henries = parse_eng_value(&self.vrm_l_str)?;
        self.params.plane_dcr_ohms = parse_eng_value(&self.plane_dcr_str)?;

        for i in 0..self.params.banks.len() {
            self.params.banks[i].c_farads = parse_eng_value(&self.bank_strs[i].c)?.max(1e-15);
            self.params.banks[i].esr_ohms = parse_eng_value(&self.bank_strs[i].esr)?.max(1e-9);
            self.params.banks[i].esl_henries = parse_eng_value(&self.bank_strs[i].esl)?.max(0.0);
            self.params.banks[i].lmount_henries = parse_eng_value(&self.bank_strs[i].lmount)?.max(0.0);
            self.params.banks[i].qty = self.bank_strs[i]
                .qty
                .trim()
                .parse::<usize>()
                .map_err(|_| format!("Invalid Qty for {}", self.params.banks[i].name))?;
        }

        self.params.load_step_a = parse_eng_value(&self.load_step_str)?.max(1e-6);
        self.params.delta_v_mv = parse_eng_value(&self.delta_v_str)?.max(1e-6);
        self.params.rise_time_us = parse_eng_value(&self.rise_time_str)?.max(1e-6);
        self.params.direct_z_target_ohms = parse_eng_value(&self.direct_z_str)?.max(1e-9);
        self.params.direct_fmax_mhz = parse_eng_value(&self.direct_fmax_str)?.max(1e-4);
        self.params.asic_pwr_pins = self
            .asic_pwr_pins_str
            .trim()
            .parse::<usize>()
            .map_err(|_| "Invalid ASIC Pwr Pins count".to_string())?;
        Ok(())
    }

    fn run_ac_sim(&mut self, clear_orig: bool, clear_tol: bool) {
        if let Err(e) = self.sync_inputs_to_params() {
            self.status_msg = format!("Input Error: {}", e);
            return;
        }
        let freqs = build_log_freqs();
        let res = solve_pdn_ac(&self.params, self.vrm_s2p.as_ref(), &freqs);
        if clear_orig {
            self.orig_sim = None;
        }
        if clear_tol {
            self.tol = None;
        }
        self.rogue = None;
        self.sim = Some(res);
        self.status_msg = "PDN impedance computed (1024 log points, 100 Hz - 300 MHz).".to_string();
    }

    fn start_browse_s2p(&mut self) {
        if self.file_rx.is_some() {
            return;
        }
        let (tx, rx) = mpsc::channel();
        self.file_rx = Some(rx);
        std::thread::spawn(move || {
            let picked = rfd::FileDialog::new()
                .add_filter("Touchstone 2-Port (*.s2p)", &["s2p", "S2P"])
                .add_filter("All Files", &["*"])
                .pick_file();
            let _ = tx.send(picked);
        });
    }

    fn start_rogue_waves(&mut self) {
        if self.rpt_rx.is_some() || self.opt_rx.is_some() || self.tol_rx.is_some() {
            return;
        }
        self.run_ac_sim(false, false);
        let Some(sim) = self.sim.clone() else { return };
        let tol_sim = self.tol.as_ref().map(|t| t.contour_sim.clone());
        let di = self.params.load_step_a;
        let spec_v = self.params.spec_max_wf_volts();

        let (tx, rx) = mpsc::channel();
        self.rpt_rx = Some(rx);
        self.status_msg = "Computing MTT + upsampled linear RPT (100 Hz - Fmax @ 100 Hz)...".to_string();

        std::thread::spawn(move || {
            let rw = compute_rogue_waves(&sim, di, spec_v);
            let tol_rw = tol_sim.map(|ts| compute_rogue_waves(&ts, di, spec_v));
            let _ = tx.send((rw, tol_rw));
        });
    }

    fn start_tolerance(&mut self) {
        if self.rpt_rx.is_some() || self.opt_rx.is_some() || self.tol_rx.is_some() {
            return;
        }
        self.run_ac_sim(false, true);
        let params_clone = self.params.clone();
        let s2p_clone = self.vrm_s2p.clone();
        let (tx, rx) = mpsc::channel();
        self.tol_rx = Some(rx);
        self.status_msg = "Running +/-20% C & ESR tolerance analysis + rogue wave recalculation...".to_string();

        std::thread::spawn(move || {
            let res = run_tolerance_analysis(&params_clone, s2p_clone.as_ref());
            let _ = tx.send(res);
        });
    }

    fn start_optimization(&mut self) {
        if self.rpt_rx.is_some() || self.opt_rx.is_some() || self.tol_rx.is_some() {
            return;
        }
        if let Err(e) = self.sync_inputs_to_params() {
            self.status_msg = format!("Input Error: {}", e);
            return;
        }
        let freqs = build_log_freqs();
        let pre_sim = solve_pdn_ac(&self.params, self.vrm_s2p.as_ref(), &freqs);
        self.orig_sim = Some(pre_sim);
        self.tol = None;

        let params_clone = self.params.clone();
        let s2p_clone = self.vrm_s2p.clone();
        let (tx, rx) = mpsc::channel();
        self.opt_rx = Some(rx);
        self.status_msg = format!(
            "Optimizing quantities (matching {} ASIC power pins for MLCCs)...",
            params_clone.asic_pwr_pins
        );

        std::thread::spawn(move || {
            let res = optimize_quantities(&params_clone, s2p_clone.as_ref());
            let _ = tx.send(res);
        });
    }

    fn poll_background(&mut self, ctx: &egui::Context) {
        if let Some(rx) = &self.file_rx {
            if let Ok(maybe_path) = rx.try_recv() {
                self.file_rx = None;
                if let Some(path) = maybe_path {
                    match VrmS2pModel::from_file(&path) {
                        Ok(model) => {
                            self.status_msg = format!(
                                "Loaded VRM S2P: {} ({} pts, Z0={} \u{03A9})",
                                model.file_name,
                                model.freqs_hz.len(),
                                model.z0
                            );
                            self.vrm_s2p = Some(model);
                            self.params.vrm_mode = VrmMode::SParameter2Port;
                            self.run_ac_sim(true, true);
                        }
                        Err(e) => {
                            self.status_msg = format!("S2P Load Error: {}", e);
                        }
                    }
                }
            }
        }

        if let Some(rx) = &self.rpt_rx {
            if let Ok((rw, maybe_tol_rw)) = rx.try_recv() {
                self.rpt_rx = None;
                if let (Some(tol_res), Some(tol_rw)) = (self.tol.as_mut(), maybe_tol_rw) {
                    tol_res.contour_rogue = tol_rw;
                }
                self.status_msg = format!(
                    "Rogue waves computed in {:.3}s ({} pts @ 100Hz): MTT {:.2} mV, RPT {:.2} mV.",
                    rw.rpt_elapsed_secs,
                    rw.rpt_points,
                    rw.noise_mtt_v * 1e3,
                    rw.noise_rpt_v * 1e3
                );
                self.rogue = Some(rw);
            }
        }

        if let Some(rx) = &self.tol_rx {
            if let Ok(tol_res) = rx.try_recv() {
                self.tol_rx = None;
                if tol_res.active_bank_count == 0 {
                    self.status_msg = "Tolerance Analysis: No active capacitor banks (Qty > 0) to vary.".to_string();
                } else {
                    self.status_msg = format!(
                        "Tolerance Analysis (+/-20% C & ESR, {} curves, {:.2}s): Tol Margin {:.3} m\u{03A9}, Tol Worst RW {:.2} mV.",
                        tol_res.num_combinations,
                        tol_res.elapsed_secs,
                        tol_res.contour_sim.z_margin_min_ohms * 1e3,
                        tol_res.contour_rogue.worst_noise_v * 1e3
                    );
                }
                self.tol = Some(tol_res);
            }
        }

        if let Some(rx) = &self.opt_rx {
            if let Ok(res) = rx.try_recv() {
                self.opt_rx = None;
                for (i, &q) in res.best_qtys.iter().enumerate() {
                    self.params.banks[i].qty = q;
                    self.bank_strs[i].qty = q.to_string();
                }
                let bulk_sum: usize = res.best_qtys[0..2].iter().sum();
                let mlcc_sum: usize = res.best_qtys[2..8].iter().sum();
                self.sim = Some(res.best_sim);
                self.rogue = None;
                self.status_msg = format!(
                    "Optimization finished: Bulk={}, MLCC={} (matched {} ASIC pins).",
                    bulk_sum, mlcc_sum, self.params.asic_pwr_pins
                );
            }
        }

        if self.rpt_rx.is_some()
            || self.opt_rx.is_some()
            || self.tol_rx.is_some()
            || self.file_rx.is_some()
        {
            ctx.request_repaint_after(Duration::from_millis(50));
        }
    }

    fn draw_header(&self, ui: &mut egui::Ui, pal: &Palette) {
        ui.with_layout(egui::Layout::top_down(egui::Align::Max), |ui| {
            ui.label(
                RichText::new("Created by Istvan Nagy, for digital motherboard power rail frequency domain analysis")
                    .size(11.5)
                    .color(pal.text_muted),
            );
        });
    }

    fn draw_schematic(&self, ui: &mut egui::Ui, pal: &Palette) {
        let avail_w = ui.available_width().max(400.0);
        let height = 136.0;
        let (rect, _) = ui.allocate_exact_size(Vec2::new(avail_w, height), Sense::hover());
        let p = ui.painter_at(rect);

        p.rect_filled(rect, 4.0, pal.bg_panel);
        p.rect_stroke(rect, 4.0, Stroke::new(1.2, pal.border));

        let y_rail = rect.top() + 28.0;
        let y_gnd = rect.bottom() - 16.0;
        let n_cols = 11.0_f32;
        let col_w = rect.width() / n_cols;
        let col_x = |idx: usize| rect.left() + col_w * (idx as f32 + 0.5);

        let wire_stroke = Stroke::new(1.8, pal.wire);
        let dim_stroke = Stroke::new(1.2, pal.border);

        p.line_segment([Pos2::new(col_x(0), y_rail), Pos2::new(col_x(10) - 34.0, y_rail)], wire_stroke);

        let x0 = col_x(0);
        let vrm_rect = Rect::from_center_size(Pos2::new(x0, y_rail + 42.0), Vec2::new((col_w * 0.84).min(118.0), 54.0));
        p.rect_filled(vrm_rect, 4.0, pal.bg_app);
        p.rect_stroke(vrm_rect, 4.0, Stroke::new(1.8, pal.accent));
        p.line_segment([Pos2::new(x0, y_rail), Pos2::new(x0, vrm_rect.top())], wire_stroke);
        p.line_segment([Pos2::new(x0, vrm_rect.bottom()), Pos2::new(x0, y_gnd)], wire_stroke);
        draw_gnd(&p, Pos2::new(x0, y_gnd), wire_stroke);

        let vrm_title = match self.params.vrm_mode {
            VrmMode::SParameter2Port => "VRM (S-Par)",
            VrmMode::LumpedRL => "VRM (RL)",
        };
        p.text(
            Pos2::new(x0, vrm_rect.top() + 14.0),
            egui::Align2::CENTER_CENTER,
            vrm_title,
            FontId::proportional(12.0),
            pal.text_main,
        );
        let vrm_sub = match self.params.vrm_mode {
            VrmMode::SParameter2Port => self
                .vrm_s2p
                .as_ref()
                .map(|m| truncate_str(&m.file_name, 14))
                .unwrap_or_else(|| "No .s2p loaded".to_string()),
            VrmMode::LumpedRL => format!("{}\u{03A9} / {}", self.params.vrm_r_ohms, format_si(self.params.vrm_l_henries)),
        };
        p.text(
            Pos2::new(x0, vrm_rect.top() + 34.0),
            egui::Align2::CENTER_CENTER,
            vrm_sub,
            FontId::proportional(10.0),
            pal.text_muted,
        );

        let x1 = col_x(1);
        let res_rect = Rect::from_center_size(Pos2::new(x1, y_rail), Vec2::new((col_w * 0.65).min(68.0), 16.0));
        p.rect_filled(res_rect, 2.0, pal.bg_panel);
        p.rect_stroke(res_rect, 2.0, wire_stroke);
        p.text(
            Pos2::new(x1, y_rail - 15.0),
            egui::Align2::CENTER_CENTER,
            "Plane DCR",
            FontId::proportional(11.0),
            pal.text_main,
        );
        p.text(
            Pos2::new(x1, y_rail + 18.0),
            egui::Align2::CENTER_CENTER,
            format!("{:.4} \u{03A9}", self.params.plane_dcr_ohms),
            FontId::proportional(10.5),
            pal.text_muted,
        );

        for (i, bank) in self.params.banks.iter().enumerate() {
            let xc = col_x(2 + i);
            let active = bank.qty > 0;
            let st = if active { wire_stroke } else { dim_stroke };
            let txt_col = if active { pal.text_main } else { pal.text_muted };

            p.text(
                Pos2::new(xc, rect.top() + 11.0),
                egui::Align2::CENTER_CENTER,
                format!("{} (x{})", bank.name, bank.qty),
                FontId::proportional(11.0),
                txt_col,
            );

            p.circle_filled(Pos2::new(xc, y_rail), 2.5, if active { pal.wire } else { pal.border });
            p.line_segment([Pos2::new(xc, y_rail), Pos2::new(xc, y_rail + 10.0)], st);

            let y_esl = y_rail + 18.0;
            p.circle_stroke(Pos2::new(xc, y_esl), 4.5, st);
            p.line_segment([Pos2::new(xc, y_esl + 4.5), Pos2::new(xc, y_esl + 13.0)], st);

            let y_cap = y_esl + 13.0;
            p.line_segment([Pos2::new(xc - 10.0, y_cap), Pos2::new(xc + 10.0, y_cap)], st);
            p.line_segment([Pos2::new(xc - 10.0, y_cap + 6.0), Pos2::new(xc + 10.0, y_cap + 6.0)], st);
            p.line_segment([Pos2::new(xc, y_cap + 6.0), Pos2::new(xc, y_cap + 14.0)], st);

            let r_box = Rect::from_center_size(Pos2::new(xc, y_cap + 21.0), Vec2::new(10.0, 14.0));
            p.rect_stroke(r_box, 1.0, st);

            p.line_segment([Pos2::new(xc, r_box.bottom()), Pos2::new(xc, y_gnd)], st);
            draw_gnd(&p, Pos2::new(xc, y_gnd), st);

            p.text(
                Pos2::new(xc + 13.0, y_cap + 3.0),
                egui::Align2::LEFT_CENTER,
                format_si(bank.c_farads),
                FontId::proportional(10.0),
                txt_col,
            );
        }

        let xa = col_x(10);
        let bga_rect = Rect::from_center_size(Pos2::new(xa, y_rail + 41.0), Vec2::new(72.0, 62.0));
        let sub_color = if pal.is_light {
            Color32::from_rgb(28, 95, 65)
        } else {
            Color32::from_rgb(30, 105, 70)
        };
        p.rect_filled(bga_rect, 4.0, sub_color);
        p.rect_stroke(bga_rect, 4.0, Stroke::new(1.5, pal.wire));

        let die_rect = Rect::from_center_size(bga_rect.center(), Vec2::new(46.0, 38.0));
        p.rect_filled(die_rect, 2.0, Color32::from_rgb(45, 50, 58));
        p.rect_stroke(die_rect, 2.0, Stroke::new(1.0, Color32::from_rgb(175, 185, 195)));

        p.circle_filled(Pos2::new(bga_rect.left() + 7.0, bga_rect.top() + 7.0), 2.5, Color32::from_rgb(235, 200, 70));
        for bx in 0..7 {
            let ball_x = bga_rect.left() + 9.0 + bx as f32 * 9.0;
            p.circle_filled(Pos2::new(ball_x, bga_rect.bottom() + 4.0), 2.2, Color32::from_rgb(195, 200, 210));
        }

        p.line_segment([Pos2::new(col_x(10) - 34.0, y_rail), Pos2::new(bga_rect.center().x, y_rail)], wire_stroke);
        p.line_segment([Pos2::new(bga_rect.center().x, y_rail), Pos2::new(bga_rect.center().x, bga_rect.top())], wire_stroke);
        p.line_segment([Pos2::new(bga_rect.center().x, bga_rect.bottom() + 6.0), Pos2::new(bga_rect.center().x, y_gnd)], wire_stroke);
        draw_gnd(&p, Pos2::new(bga_rect.center().x, y_gnd), wire_stroke);

        let pins_disp = self
            .asic_pwr_pins_str
            .trim()
            .parse::<usize>()
            .unwrap_or(self.params.asic_pwr_pins);
        p.text(
            die_rect.center(),
            egui::Align2::CENTER_CENTER,
            format!("ASIC\n{} Pins\n1A AC", pins_disp),
            FontId::proportional(9.0),
            Color32::from_rgb(240, 244, 248),
        );
    }

    fn draw_parameters_and_controls(&mut self, ui: &mut egui::Ui, pal: &Palette) {
        let busy = self.rpt_rx.is_some() || self.opt_rx.is_some() || self.tol_rx.is_some();

        egui::Frame::group(ui.style())
            .fill(pal.bg_panel)
            .stroke(Stroke::new(1.4, pal.divider))
            .inner_margin(6.0)
            .show(ui, |ui| {
                egui::ScrollArea::horizontal().id_salt("param_scroll").show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.vertical(|ui| {
                            ui.set_min_width(168.0);
                            ui.label(RichText::new("VRM & Plane DCR").strong().color(pal.accent));
                            ui.horizontal(|ui| {
                                ui.radio_value(&mut self.params.vrm_mode, VrmMode::LumpedRL, "RL");
                                ui.radio_value(&mut self.params.vrm_mode, VrmMode::SParameter2Port, "S2P");
                            });
                            ui.horizontal(|ui| {
                                ui.label("R_vrm (\u{03A9}):");
                                ui.add(egui::TextEdit::singleline(&mut self.vrm_r_str).desired_width(68.0));
                            });
                            ui.horizontal(|ui| {
                                ui.label("L_vrm (H):");
                                ui.add(egui::TextEdit::singleline(&mut self.vrm_l_str).desired_width(68.0));
                            });
                            ui.horizontal(|ui| {
                                ui.label("Plane (\u{03A9}):");
                                ui.add(egui::TextEdit::singleline(&mut self.plane_dcr_str).desired_width(68.0));
                            });
                        });

                        draw_v_divider(ui, pal.divider, 128.0);

                        for i in 0..self.params.banks.len() {
                            let name = self.params.banks[i].name;
                            ui.vertical(|ui| {
                                ui.set_min_width(102.0);
                                ui.label(RichText::new(name).strong().color(pal.accent));
                                ui.horizontal(|ui| {
                                    ui.label("C:");
                                    ui.add(egui::TextEdit::singleline(&mut self.bank_strs[i].c).desired_width(64.0));
                                });
                                ui.horizontal(|ui| {
                                    ui.label("ESR:");
                                    ui.add(egui::TextEdit::singleline(&mut self.bank_strs[i].esr).desired_width(56.0));
                                });
                                ui.horizontal(|ui| {
                                    ui.label("ESL:");
                                    ui.add(egui::TextEdit::singleline(&mut self.bank_strs[i].esl).desired_width(56.0));
                                });
                                ui.horizontal(|ui| {
                                    ui.label("Lmnt:");
                                    ui.add(egui::TextEdit::singleline(&mut self.bank_strs[i].lmount).desired_width(50.0));
                                });
                                ui.horizontal(|ui| {
                                    ui.label(RichText::new("Qty:").strong());
                                    ui.add(egui::TextEdit::singleline(&mut self.bank_strs[i].qty).desired_width(50.0));
                                });
                            });
                            if i + 1 < self.params.banks.len() {
                                draw_v_divider(ui, pal.divider, 128.0);
                            }
                        }
                    });
                });

                draw_h_divider(ui, pal.divider);

                ui.horizontal_wrapped(|ui| {
                    ui.label(RichText::new("Target Impedance:").strong().color(pal.accent));
                    ui.radio_value(&mut self.params.target_mode, TargetMode::Calculated, "Calc (dV / 0.63*dI)");
                    ui.radio_value(&mut self.params.target_mode, TargetMode::Direct, "Direct Entry");

                    draw_v_divider(ui, pal.divider, 20.0);

                    ui.label("dI [A]:");
                    ui.add(egui::TextEdit::singleline(&mut self.load_step_str).desired_width(52.0));
                    ui.label("dVmax [mV]:");
                    ui.add(egui::TextEdit::singleline(&mut self.delta_v_str).desired_width(52.0));

                    if self.params.target_mode == TargetMode::Calculated {
                        ui.label("t_rise [\u{00B5}s]:");
                        ui.add(egui::TextEdit::singleline(&mut self.rise_time_str).desired_width(52.0));
                    } else {
                        ui.label("Ztarget [\u{03A9}]:");
                        ui.add(egui::TextEdit::singleline(&mut self.direct_z_str).desired_width(72.0));
                        ui.label("Fmax [MHz]:");
                        ui.add(egui::TextEdit::singleline(&mut self.direct_fmax_str).desired_width(52.0));
                    }

                    draw_v_divider(ui, pal.divider, 20.0);
                    ui.label(RichText::new("ASIC Pwr Pins (MLCC Opt Target):").strong().color(pal.accent));
                    ui.add(egui::TextEdit::singleline(&mut self.asic_pwr_pins_str).desired_width(56.0));
                });

                draw_h_divider(ui, pal.divider);

                ui.horizontal_wrapped(|ui| {
                    if ui.add_enabled(!busy, egui::Button::new("Browse VRM S-Par")).clicked() {
                        self.start_browse_s2p();
                    }
                    if ui.add_enabled(!busy, egui::Button::new(RichText::new("Compute PDN Impedance").strong())).clicked() {
                        self.run_ac_sim(true, true);
                    }
                    if ui.add_enabled(!busy, egui::Button::new(RichText::new("Compute Rogue Waves").strong())).clicked() {
                        self.start_rogue_waves();
                    }
                    if ui.add_enabled(!busy, egui::Button::new(RichText::new("Tolerance Analysis").strong())).clicked() {
                        self.start_tolerance();
                    }
                    if ui.add_enabled(!busy, egui::Button::new(RichText::new("Optimize").strong())).clicked() {
                        self.start_optimization();
                    }
                    if ui.button(RichText::new("Lmount Estimator").strong()).clicked() {
                        self.lmount_popup.open = true;
                        self.lmount_popup.recompute();
                    }
                    if ui.button(RichText::new("DC/Temp Derating").strong()).clicked() {
                        let idx = self.derating_popup.target_bank_idx;
                        self.derating_popup.pull_from_bank(&self.params.banks[idx]);
                        self.derating_popup.open = true;
                    }

                    draw_v_divider(ui, pal.divider, 20.0);
                    ui.label("Theme:");
                    let mut changed = false;
                    changed |= ui.radio_value(&mut self.theme_choice, ThemeChoice::AutoWin11, "Win11 Auto").changed();
                    changed |= ui.radio_value(&mut self.theme_choice, ThemeChoice::Light, "Light").changed();
                    changed |= ui.radio_value(&mut self.theme_choice, ThemeChoice::Dark, "Dark").changed();
                    if changed {
                        self.apply_egui_theme(ui.ctx());
                    }

                    draw_v_divider(ui, pal.divider, 20.0);
                    ui.label(RichText::new(&self.status_msg).color(pal.text_muted));
                });
            });
    }

    fn draw_metrics_panel(&self, ui: &mut egui::Ui, pal: &Palette, panel_w: f32, panel_h: f32) {
        egui::Frame::group(ui.style())
            .fill(pal.bg_panel)
            .stroke(Stroke::new(1.4, pal.divider))
            .inner_margin(8.0)
            .show(ui, |ui| {
                let inner_w = (panel_w - 20.0).max(120.0);
                let inner_h = (panel_h - 20.0).max(120.0);
                ui.set_min_size(Vec2::new(inner_w, inner_h));
                ui.set_max_size(Vec2::new(inner_w, inner_h));

                egui::ScrollArea::vertical()
                    .id_salt("metrics_scroll")
                    .auto_shrink([false, false])
                    .show(ui, |ui| {
                        ui.set_width(inner_w - 10.0);

                        let row = |ui: &mut egui::Ui, txt: RichText| {
                            ui.add(egui::Label::new(txt).wrap());
                        };

                        row(ui, RichText::new("PDN RESULTS & MARGINS").strong().size(14.0).color(pal.accent));
                        draw_h_divider(ui, pal.divider);

                        if let Some(sim) = &self.sim {
                            let pass_col = if sim.pass_z { pal.pass_color } else { pal.fail_color };
                            let pass_txt = if sim.pass_z { "PASS" } else { "FAIL" };

                            row(
                                ui,
                                RichText::new(format!(
                                    "Total Capacitance: {}F (Bulk: {}F | MLCC: {}F)",
                                    format_si(sim.total_cap_farads),
                                    format_si(sim.total_bulk_cap_farads),
                                    format_si(sim.total_mlcc_cap_farads)
                                ))
                                .strong(),
                            );
                            row(
                                ui,
                                RichText::new(format!(
                                    "Total Caps: Bulk {} | MLCC {} (ASIC Pins: {})",
                                    sim.total_bulk_qty, sim.total_mlcc_qty, self.params.asic_pwr_pins
                                ))
                                .color(pal.text_muted),
                            );
                            row(
                                ui,
                                RichText::new(format!(
                                    "Ztarget: {:.4} m\u{03A9} (up to {:.3} MHz)",
                                    sim.z_target_val * 1e3,
                                    sim.fmax_hz / 1e6
                                ))
                                .strong(),
                            );
                            row(
                                ui,
                                RichText::new(format!(
                                    "Z Margin (min): {:.4} m\u{03A9} @ {}Hz",
                                    sim.z_margin_min_ohms * 1e3,
                                    format_freq_short(sim.z_margin_freq_hz)
                                ))
                                .strong()
                                .color(pass_col),
                            );
                            row(
                                ui,
                                RichText::new(format!("Target Impedance Check: {}", pass_txt))
                                    .strong()
                                    .color(pass_col),
                            );

                            draw_h_divider(ui, pal.divider);
                            row(ui, RichText::new("ROGUE WAVE AMPLITUDES").strong().color(pal.accent));
                            row(ui, RichText::new(format!("Spec Max Noise: {:.2} mV", self.params.spec_max_wf_volts() * 1e3)));

                            if let Some(rw) = &self.rogue {
                                let mtt_col = if rw.pass_mtt { pal.pass_color } else { pal.fail_color };
                                let rpt_col = if rw.pass_rpt { pal.pass_color } else { pal.fail_color };
                                let all_col = if rw.pass_all { pal.pass_color } else { pal.fail_color };

                                row(
                                    ui,
                                    RichText::new(format!(
                                        "MTT Amplitude: {:.3} mV ({})",
                                        rw.noise_mtt_v * 1e3,
                                        if rw.pass_mtt { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(mtt_col),
                                );
                                if rw.mtt_peak_freqs_hz.is_empty() {
                                    row(ui, RichText::new("MTT Peaks (< Fmax): None detected").color(pal.text_muted));
                                } else {
                                    let pstr: Vec<String> = rw
                                        .mtt_peak_freqs_hz
                                        .iter()
                                        .map(|&f| format!("{}Hz", format_freq_short(f)))
                                        .collect();
                                    row(
                                        ui,
                                        RichText::new(format!(
                                            "MTT Peaks ({}): {}",
                                            pstr.len(),
                                            pstr.join(", ")
                                        ))
                                        .color(pal.text_main),
                                    );
                                }
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "RPT (Upsampled Linear): {:.3} mV ({})",
                                        rw.noise_rpt_v * 1e3,
                                        if rw.pass_rpt { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(rpt_col),
                                );
                                row(
                                    ui,
                                    RichText::new(format!("Worst Rogue Wave: {:.3} mV", rw.worst_noise_v * 1e3)).strong(),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Overall PDN Check: {}",
                                        if rw.pass_all { "PASS ALL" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .size(14.0)
                                    .color(all_col),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "RPT Grid: {} pts @ 100 Hz ({:.3} s)",
                                        rw.rpt_points, rw.rpt_elapsed_secs
                                    ))
                                    .color(pal.text_muted),
                                );
                            } else {
                                row(
                                    ui,
                                    RichText::new("Click 'Compute Rogue Waves' to run MTT + upsampled linear RPT.").color(pal.text_muted),
                                );
                            }

                            if let Some(tol_res) = &self.tol {
                                draw_h_divider(ui, pal.divider);
                                row(
                                    ui,
                                    RichText::new("TOLERANCE ANALYSIS (tolerance-contour)")
                                        .strong()
                                        .color(pal.curve_tol),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Variation: \u{00B1}20% C & ESR ({} active banks, {} corners, {:.2}s)",
                                        tol_res.active_bank_count, tol_res.num_combinations, tol_res.elapsed_secs
                                    ))
                                    .color(pal.text_muted),
                                );

                                let t_sim = &tol_res.contour_sim;
                                let t_rw = &tol_res.contour_rogue;
                                let t_z_col = if t_sim.pass_z { pal.pass_color } else { pal.fail_color };
                                let t_mtt_col = if t_rw.pass_mtt { pal.pass_color } else { pal.fail_color };
                                let t_rpt_col = if t_rw.pass_rpt { pal.pass_color } else { pal.fail_color };
                                let t_all_col = if t_rw.pass_all { pal.pass_color } else { pal.fail_color };

                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Tol Z Margin (min): {:.4} m\u{03A9} @ {}Hz ({})",
                                        t_sim.z_margin_min_ohms * 1e3,
                                        format_freq_short(t_sim.z_margin_freq_hz),
                                        if t_sim.pass_z { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(t_z_col),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Tol MTT Amplitude: {:.3} mV ({})",
                                        t_rw.noise_mtt_v * 1e3,
                                        if t_rw.pass_mtt { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(t_mtt_col),
                                );
                                if t_rw.mtt_peak_freqs_hz.is_empty() {
                                    row(ui, RichText::new("Tol MTT Peaks (< Fmax): None").color(pal.text_muted));
                                } else {
                                    let pstr: Vec<String> = t_rw
                                        .mtt_peak_freqs_hz
                                        .iter()
                                        .map(|&f| format!("{}Hz", format_freq_short(f)))
                                        .collect();
                                    row(
                                        ui,
                                        RichText::new(format!("Tol MTT Peaks ({}): {}", pstr.len(), pstr.join(", ")))
                                            .color(pal.text_main),
                                    );
                                }
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Tol RPT (Upsampled Linear): {:.3} mV ({})",
                                        t_rw.noise_rpt_v * 1e3,
                                        if t_rw.pass_rpt { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(t_rpt_col),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Tol Worst Rogue Wave: {:.3} mV | Flatness: {:.3}",
                                        t_rw.worst_noise_v * 1e3,
                                        t_sim.combined_flatness
                                    )),
                                );
                                row(
                                    ui,
                                    RichText::new(format!(
                                        "Tol Worst-Case Check: {}",
                                        if t_rw.pass_all { "PASS ALL" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(t_all_col),
                                );
                            }

                            draw_h_divider(ui, pal.divider);
                            row(ui, RichText::new("QUALITY FACTOR & FLATNESS").strong().color(pal.accent));
                            let q_col = if sim.pass_q { pal.pass_color } else { pal.fail_color };
                            row(
                                ui,
                                RichText::new(format!(
                                    "Max Q (limit <= 2.5): {:.3} ({})",
                                    sim.max_q,
                                    if sim.pass_q { "PASS" } else { "FAIL" }
                                ))
                                .strong()
                                .color(q_col),
                            );
                            row(ui, RichText::new(format!("Combined Flatness: {:.3}", sim.combined_flatness)));
                            row(
                                ui,
                                RichText::new(format!(
                                    "Int Zdev: {:.3} | PrPk: {:.3} | SrPk: {:.3}",
                                    sim.int_zdev_rel, sim.int_pr_pk, sim.int_sr_pk
                                ))
                                .color(pal.text_muted),
                            );

                            if !sim.bank_q_pairs.is_empty() {
                                ui.add_space(4.0);
                                row(ui, RichText::new("Adjacent Bank Q:").strong());
                                for (label, qv) in &sim.bank_q_pairs {
                                    let c = if *qv <= 2.5 { pal.text_main } else { pal.fail_color };
                                    row(ui, RichText::new(format!("  {}: {:.2}", label, qv)).color(c));
                                }
                            }

                            ui.add_space(4.0);
                            row(ui, RichText::new("Active Bank SRFs:").strong());
                            for b in &self.params.banks {
                                if b.qty > 0 {
                                    row(
                                        ui,
                                        RichText::new(format!(
                                            "  {} (x{}): {}Hz",
                                            b.name,
                                            b.qty,
                                            format_freq_short(b.srf_hz())
                                        )),
                                    );
                                }
                            }
                        }
                    });
            });
    }

    fn draw_impedance_plot(&mut self, ui: &mut egui::Ui, pal: &Palette, panel_w: f32, panel_h: f32) {
        egui::Frame::group(ui.style())
            .fill(pal.bg_panel)
            .stroke(Stroke::new(1.4, pal.divider))
            .inner_margin(6.0)
            .show(ui, |ui| {
                let inner_w = (panel_w - 16.0).max(200.0);
                let inner_h = (panel_h - 16.0).max(200.0);
                ui.set_min_size(Vec2::new(inner_w, inner_h));
                ui.set_max_size(Vec2::new(inner_w, inner_h));

                ui.horizontal_wrapped(|ui| {
                    ui.label(RichText::new("PDN IMPEDANCE vs TARGET (100 Hz - 300 MHz)").strong().color(pal.accent));
                    draw_v_divider(ui, pal.divider, 18.0);

                    if ui.button("H Zoom +").clicked() {
                        let mid = 0.5 * (self.plot_bounds.log_f_min + self.plot_bounds.log_f_max);
                        let half = 0.35 * (self.plot_bounds.log_f_max - self.plot_bounds.log_f_min);
                        self.plot_bounds.log_f_min = mid - half.max(0.2);
                        self.plot_bounds.log_f_max = mid + half.max(0.2);
                    }
                    if ui.button("H Zoom -").clicked() {
                        let mid = 0.5 * (self.plot_bounds.log_f_min + self.plot_bounds.log_f_max);
                        let half = 0.7 * (self.plot_bounds.log_f_max - self.plot_bounds.log_f_min);
                        self.plot_bounds.log_f_min = (mid - half).max(1.0);
                        self.plot_bounds.log_f_max = (mid + half).min(10.0);
                    }
                    if ui.button("V Zoom +").clicked() {
                        let mid = 0.5 * (self.plot_bounds.log_z_min + self.plot_bounds.log_z_max);
                        let half = 0.35 * (self.plot_bounds.log_z_max - self.plot_bounds.log_z_min);
                        self.plot_bounds.log_z_min = mid - half.max(0.2);
                        self.plot_bounds.log_z_max = mid + half.max(0.2);
                    }
                    if ui.button("V Zoom -").clicked() {
                        let mid = 0.5 * (self.plot_bounds.log_z_min + self.plot_bounds.log_z_max);
                        let half = 0.7 * (self.plot_bounds.log_z_max - self.plot_bounds.log_z_min);
                        self.plot_bounds.log_z_min = (mid - half).max(-8.0);
                        self.plot_bounds.log_z_max = (mid + half).min(3.0);
                    }
                    if ui.button("Reset Zoom").clicked() {
                        self.plot_bounds = PlotBounds::default();
                    }

                    draw_v_divider(ui, pal.divider, 18.0);
                    ui.label(RichText::new("\u{25A0} PDN").color(pal.curve_pdn));
                    ui.label(RichText::new("\u{25A0} Target").color(pal.curve_target));
                    if self.orig_sim.is_some() {
                        ui.label(RichText::new("--- Original").color(pal.curve_orig));
                    }
                    if self.tol.is_some() {
                        ui.label(RichText::new("\u{25A0} tolerance-contour").strong().color(pal.curve_tol));
                    }
                });

                let avail = ui.available_size();
                let outer_rect_size = Vec2::new(avail.x.max(180.0), avail.y.max(180.0));
                let (outer_rect, response) = ui.allocate_exact_size(outer_rect_size, Sense::click_and_drag());
                let p = ui.painter_at(outer_rect);

                p.rect_filled(outer_rect, 2.0, pal.bg_plot);

                let pad_left = 64.0;
                let pad_right = 18.0;
                let pad_top = 14.0;
                let pad_bottom = 34.0;
                let plot_rect = Rect::from_min_max(
                    Pos2::new(outer_rect.left() + pad_left, outer_rect.top() + pad_top),
                    Pos2::new(outer_rect.right() - pad_right, outer_rect.bottom() - pad_bottom),
                );
                if plot_rect.width() < 20.0 || plot_rect.height() < 20.0 {
                    return;
                }

                if response.dragged() {
                    let delta = response.drag_delta();
                    let df = -(delta.x as f64 / plot_rect.width() as f64)
                        * (self.plot_bounds.log_f_max - self.plot_bounds.log_f_min);
                    let dz = (delta.y as f64 / plot_rect.height() as f64)
                        * (self.plot_bounds.log_z_max - self.plot_bounds.log_z_min);
                    self.plot_bounds.log_f_min += df;
                    self.plot_bounds.log_f_max += df;
                    self.plot_bounds.log_z_min += dz;
                    self.plot_bounds.log_z_max += dz;
                }
                if response.hovered() {
                    let scroll = ui.input(|i| i.smooth_scroll_delta.y);
                    if scroll.abs() > 0.1 {
                        let factor = if scroll > 0.0 { 0.88 } else { 1.13 };
                        let f_mid = 0.5 * (self.plot_bounds.log_f_min + self.plot_bounds.log_f_max);
                        let z_mid = 0.5 * (self.plot_bounds.log_z_min + self.plot_bounds.log_z_max);
                        let fh = 0.5 * (self.plot_bounds.log_f_max - self.plot_bounds.log_f_min) * factor;
                        let zh = 0.5 * (self.plot_bounds.log_z_max - self.plot_bounds.log_z_min) * factor;
                        self.plot_bounds.log_f_min = f_mid - fh.max(0.2);
                        self.plot_bounds.log_f_max = f_mid + fh.max(0.2);
                        self.plot_bounds.log_z_min = z_mid - zh.max(0.2);
                        self.plot_bounds.log_z_max = z_mid + zh.max(0.2);
                    }
                }

                let lf_min = self.plot_bounds.log_f_min;
                let lf_max = self.plot_bounds.log_f_max;
                let lz_min = self.plot_bounds.log_z_min;
                let lz_max = self.plot_bounds.log_z_max;

                let to_x = |lf: f64| -> f32 {
                    plot_rect.left() + ((lf - lf_min) / (lf_max - lf_min)) as f32 * plot_rect.width()
                };
                let to_y = |lz: f64| -> f32 {
                    plot_rect.bottom() - ((lz - lz_min) / (lz_max - lz_min)) as f32 * plot_rect.height()
                };

                let f_dec_min = lf_min.floor() as i32;
                let f_dec_max = lf_max.ceil() as i32;
                for dec in f_dec_min..=f_dec_max {
                    for mult in 1..=9 {
                        let lf = dec as f64 + (mult as f64).log10();
                        if lf < lf_min || lf > lf_max {
                            continue;
                        }
                        let x = to_x(lf);
                        let stroke = if mult == 1 {
                            Stroke::new(1.1, pal.grid_major)
                        } else {
                            Stroke::new(0.7, pal.grid_minor)
                        };
                        p.line_segment([Pos2::new(x, plot_rect.top()), Pos2::new(x, plot_rect.bottom())], stroke);
                        if mult == 1 {
                            let lbl = format_freq_short(10.0_f64.powi(dec));
                            p.text(
                                Pos2::new(x, plot_rect.bottom() + 12.0),
                                egui::Align2::CENTER_CENTER,
                                lbl,
                                FontId::proportional(10.5),
                                pal.text_main,
                            );
                        }
                    }
                }

                let z_dec_min = lz_min.floor() as i32;
                let z_dec_max = lz_max.ceil() as i32;
                for dec in z_dec_min..=z_dec_max {
                    for mult in 1..=9 {
                        let lz = dec as f64 + (mult as f64).log10();
                        if lz < lz_min || lz > lz_max {
                            continue;
                        }
                        let y = to_y(lz);
                        let stroke = if mult == 1 {
                            Stroke::new(1.1, pal.grid_major)
                        } else {
                            Stroke::new(0.7, pal.grid_minor)
                        };
                        p.line_segment([Pos2::new(plot_rect.left(), y), Pos2::new(plot_rect.right(), y)], stroke);
                        if mult == 1 {
                            let val = 10.0_f64.powi(dec);
                            let lbl = if val >= 1.0 {
                                format!("{:.0} \u{03A9}", val)
                            } else if val >= 1e-3 {
                                format!("{:.0} m\u{03A9}", val * 1e3)
                            } else {
                                format!("{:.0} \u{00B5}\u{03A9}", val * 1e6)
                            };
                            p.text(
                                Pos2::new(plot_rect.left() - 6.0, y),
                                egui::Align2::RIGHT_CENTER,
                                lbl,
                                FontId::proportional(10.5),
                                pal.text_main,
                            );
                        }
                    }
                }

                p.rect_stroke(plot_rect, 0.0, Stroke::new(1.3, pal.border));

                let cp = ui.painter().with_clip_rect(plot_rect);

                if let Some(tol_res) = &self.tol {
                    let freqs = &tol_res.contour_sim.freqs_hz;
                    for curve in &tol_res.sample_curves {
                        let pts: Vec<Pos2> = freqs
                            .iter()
                            .zip(curve.iter())
                            .map(|(&f, &z)| Pos2::new(to_x(f.log10()), to_y(z.max(1e-12).log10())))
                            .collect();
                        cp.add(egui::Shape::line(pts, Stroke::new(1.0, pal.curve_tol_cloud)));
                    }
                }

                if let Some(orig) = &self.orig_sim {
                    let pts: Vec<Pos2> = orig
                        .freqs_hz
                        .iter()
                        .zip(orig.z_mag.iter())
                        .map(|(&f, &z)| Pos2::new(to_x(f.log10()), to_y(z.max(1e-12).log10())))
                        .collect();
                    for pair in pts.chunks(2) {
                        if pair.len() == 2 {
                            cp.line_segment([pair[0], pair[1]], Stroke::new(2.0, pal.curve_orig));
                        }
                    }
                }

                if let Some(sim) = &self.sim {
                    let lf_fmax = sim.fmax_hz.log10();
                    let lz_t = sim.z_target_val.max(1e-12).log10();
                    let x_start = to_x(lf_min.min(F_START_HZ.log10()));
                    let x_fmax = to_x(lf_fmax);
                    let y_targ = to_y(lz_t);
                    cp.line_segment(
                        [Pos2::new(x_start, y_targ), Pos2::new(x_fmax, y_targ)],
                        Stroke::new(2.2, pal.curve_target),
                    );
                    cp.line_segment(
                        [Pos2::new(x_fmax, y_targ), Pos2::new(x_fmax, plot_rect.top())],
                        Stroke::new(2.0, pal.curve_target),
                    );

                    let pts: Vec<Pos2> = sim
                        .freqs_hz
                        .iter()
                        .zip(sim.z_mag.iter())
                        .map(|(&f, &z)| Pos2::new(to_x(f.log10()), to_y(z.max(1e-12).log10())))
                        .collect();
                    cp.add(egui::Shape::line(pts, Stroke::new(2.4, pal.curve_pdn)));

                    if let Some(tol_res) = &self.tol {
                        let t_pts: Vec<Pos2> = tol_res
                            .contour_sim
                            .freqs_hz
                            .iter()
                            .zip(tol_res.contour_sim.z_mag.iter())
                            .map(|(&f, &z)| Pos2::new(to_x(f.log10()), to_y(z.max(1e-12).log10())))
                            .collect();
                        cp.add(egui::Shape::line(t_pts, Stroke::new(2.5, pal.curve_tol)));
                    }

                    if let Some(hover_pos) = response.hover_pos() {
                        if plot_rect.contains(hover_pos) {
                            let f_norm = ((hover_pos.x - plot_rect.left()) / plot_rect.width()) as f64;
                            let lf_cur = lf_min + f_norm * (lf_max - lf_min);
                            let f_cur = 10.0_f64.powf(lf_cur);
                            let idx = sim
                                .freqs_hz
                                .partition_point(|&f| f < f_cur)
                                .min(sim.freqs_hz.len() - 1);
                            let f_snap = sim.freqs_hz[idx];
                            let z_snap = sim.z_mag[idx];
                            let sx = to_x(f_snap.log10());
                            let sy = to_y(z_snap.max(1e-12).log10());
                            cp.line_segment(
                                [Pos2::new(sx, plot_rect.top()), Pos2::new(sx, plot_rect.bottom())],
                                Stroke::new(1.0, pal.text_muted),
                            );
                            cp.circle_filled(Pos2::new(sx, sy), 4.0, pal.curve_pdn);

                            let readout = if let Some(tol_res) = &self.tol {
                                let z_tol = tol_res.contour_sim.z_mag[idx];
                                let sy_tol = to_y(z_tol.max(1e-12).log10());
                                cp.circle_filled(Pos2::new(sx, sy_tol), 4.0, pal.curve_tol);
                                format!(
                                    "f = {}Hz   |Z| = {:.4} m\u{03A9}   |Z_tol| = {:.4} m\u{03A9}",
                                    format_freq_short(f_snap),
                                    z_snap * 1e3,
                                    z_tol * 1e3
                                )
                            } else {
                                format!(
                                    "f = {}Hz   |Z| = {:.4} m\u{03A9}",
                                    format_freq_short(f_snap),
                                    z_snap * 1e3
                                )
                            };

                            p.text(
                                Pos2::new(plot_rect.left() + 8.0, plot_rect.top() + 12.0),
                                egui::Align2::LEFT_CENTER,
                                readout,
                                FontId::monospace(12.0),
                                pal.text_main,
                            );
                        }
                    }
                }
            });
    }

    fn draw_lmount_popup(&mut self, ctx: &egui::Context, pal: &Palette) {
        if !self.lmount_popup.open {
            return;
        }
        let mut is_open = self.lmount_popup.open;
        let mut apply_to_bank: Option<(usize, f64)> = None;

        let screen = ctx.screen_rect();
        let max_w = (screen.width() - 32.0).max(480.0);
        let max_h = (screen.height() - 48.0).max(360.0);
        let def_w = 700.0_f32.min(max_w);
        let def_h = 465.0_f32.min(max_h);
        let def_pos = Pos2::new(
            (screen.center().x - def_w * 0.5).max(screen.left() + 12.0),
            (screen.center().y - def_h * 0.5).max(screen.top() + 20.0),
        );

        egui::Window::new("Lmount Estimator (3D Quasi-Static PEEC)")
            .open(&mut is_open)
            .collapsible(false)
            .resizable(true)
            .constrain_to(screen)
            .default_pos(def_pos)
            .default_size(Vec2::new(def_w, def_h))
            .max_size(Vec2::new(max_w, max_h))
            .show(ctx, |ui| {
                egui::ScrollArea::both()
                    .id_salt("lmount_popup_scroll")
                    .auto_shrink([false, false])
                    .show(ui, |ui| {
                        let mut changed = false;
                        let left_w = 375.0_f32;
                        let right_w = 285.0_f32;

                        ui.horizontal_top(|ui| {
                            ui.allocate_ui_with_layout(
                                Vec2::new(left_w, 420.0),
                                egui::Layout::top_down(egui::Align::Min),
                                |ui| {
                                    ui.set_min_width(left_w);
                                    ui.set_max_width(left_w);

                                    ui.label(RichText::new("Stackup & Via Geometry [mm]").strong().color(pal.accent));
                                    draw_h_divider(ui, pal.divider);

                                    egui::Grid::new("lmount_grid")
                                        .num_columns(2)
                                        .spacing([10.0, 4.0])
                                        .show(ui, |ui| {
                                            ui.label("Depth to PWR plane (z_pwr):");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.z_pwr_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Depth to GND plane (z_gnd):");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.z_gnd_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Via drill diameter (d):");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.drill_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Vias per pad (1..8):");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.vias_per_pad_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Via pattern:");
                                            egui::ComboBox::from_id_salt("via_pattern_combo")
                                                .width(185.0)
                                                .selected_text(self.lmount_popup.cfg.pattern.label())
                                                .show_ui(ui, |ui| {
                                                    for pat in [
                                                        ViaPattern::OppositeEnds,
                                                        ViaPattern::ViaInPadOpposite,
                                                        ViaPattern::SideAlternating,
                                                        ViaPattern::InlineAlternating,
                                                    ] {
                                                        if ui.selectable_value(&mut self.lmount_popup.cfg.pattern, pat, pat.label()).changed() {
                                                            changed = true;
                                                        }
                                                    }
                                                });
                                            ui.end_row();

                                            ui.label("Smallest PWR-GND via pitch:");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.pg_pitch_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Same-polarity via pitch:");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.same_pitch_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Pad-to-via escape length:");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.escape_len_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Escape trace width:");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.trace_w_str).desired_width(68.0)).changed();
                                            ui.end_row();

                                            ui.label("Capacitor pad span:");
                                            changed |= ui.add(egui::TextEdit::singleline(&mut self.lmount_popup.pad_span_str).desired_width(68.0)).changed();
                                            ui.end_row();
                                        });

                                    if changed {
                                        self.lmount_popup.recompute();
                                    }

                                    ui.add_space(6.0);
                                    let est = self.lmount_popup.last_est.clone();
                                    egui::Frame::group(ui.style())
                                        .fill(pal.bg_app)
                                        .stroke(Stroke::new(1.2, pal.divider))
                                        .inner_margin(6.0)
                                        .show(ui, |ui| {
                                            ui.set_width(left_w - 16.0);
                                            ui.label(
                                                RichText::new(format!(
                                                    "Estimated Lmount = {:.3} nH ({:.1} pH)",
                                                    est.total_h * 1e9,
                                                    est.total_h * 1e12
                                                ))
                                                .strong()
                                                .size(14.5)
                                                .color(pal.pass_color),
                                            );
                                            ui.label(
                                                RichText::new(format!(
                                                    "Vias: {:.1} pH | Pad/Trace: {:.1} pH | Cavity: {:.1} pH",
                                                    est.l_vias_h * 1e12,
                                                    est.l_escape_h * 1e12,
                                                    est.l_cavity_h * 1e12
                                                ))
                                                .size(11.5)
                                                .color(pal.text_muted),
                                            );

                                            ui.add_space(4.0);
                                            ui.horizontal(|ui| {
                                                ui.label("Target Bank:");
                                                egui::ComboBox::from_id_salt("lmount_bank_combo")
                                                    .width(96.0)
                                                    .selected_text(self.params.banks[self.lmount_popup.target_bank_idx].name)
                                                    .show_ui(ui, |ui| {
                                                        for (idx, b) in self.params.banks.iter().enumerate() {
                                                            ui.selectable_value(&mut self.lmount_popup.target_bank_idx, idx, b.name);
                                                        }
                                                    });
                                                if ui.button(RichText::new("Apply to Bank").strong()).clicked() {
                                                    apply_to_bank = Some((self.lmount_popup.target_bank_idx, est.total_h));
                                                }
                                            });
                                        });
                                },
                            );

                            draw_v_divider(ui, pal.divider, 395.0);

                            ui.allocate_ui_with_layout(
                                Vec2::new(right_w, 420.0),
                                egui::Layout::top_down(egui::Align::Min),
                                |ui| {
                                    ui.set_min_width(right_w);
                                    ui.set_max_width(right_w);

                                    ui.label(RichText::new("Geometry Preview (Top & Stackup)").strong().color(pal.accent));
                                    draw_h_divider(ui, pal.divider);

                                    let prev_h = 370.0_f32;
                                    let (prev_rect, _) = ui.allocate_exact_size(Vec2::new(right_w - 6.0, prev_h), Sense::hover());
                                    let p = ui.painter_at(prev_rect);
                                    p.rect_filled(prev_rect, 4.0, pal.bg_plot);
                                    p.rect_stroke(prev_rect, 4.0, Stroke::new(1.2, pal.border));

                                    let est = &self.lmount_popup.last_est;

                                    let top_rect = Rect::from_min_max(
                                        prev_rect.min,
                                        Pos2::new(prev_rect.max.x, prev_rect.top() + 205.0),
                                    );
                                    p.text(
                                        Pos2::new(top_rect.left() + 8.0, top_rect.top() + 12.0),
                                        egui::Align2::LEFT_CENTER,
                                        "Top View (Red=PWR, Blue=GND)",
                                        FontId::proportional(11.0),
                                        pal.text_muted,
                                    );

                                    let mut max_coord = (est.pad_span_m * 0.7).max(1e-3);
                                    for v in &est.vias {
                                        max_coord = max_coord.max(v.x_m.abs() * 1.4).max(v.y_m.abs() * 1.4);
                                    }
                                    let scale_xy = (top_rect.width().min(top_rect.height()) * 0.36) / max_coord as f32;
                                    let c_top = top_rect.center() + Vec2::new(0.0, 10.0);

                                    let body_w = (est.pad_span_m as f32 * scale_xy).clamp(24.0, 130.0);
                                    let body_rect = Rect::from_center_size(c_top, Vec2::new(body_w, 34.0));
                                    p.rect_stroke(body_rect, 2.0, Stroke::new(1.5, pal.wire));

                                    for v in &est.vias {
                                        let vx = c_top.x + (v.x_m as f32) * scale_xy;
                                        let vy = c_top.y - (v.y_m as f32) * scale_xy;
                                        let col = if v.is_pwr {
                                            Color32::from_rgb(225, 70, 55)
                                        } else {
                                            Color32::from_rgb(50, 145, 235)
                                        };
                                        let vr = ((self.lmount_popup.cfg.drill_mm as f32 * 0.5e-3) * scale_xy).clamp(4.0, 10.0);
                                        p.circle_filled(Pos2::new(vx, vy), vr, col);
                                        p.circle_stroke(Pos2::new(vx, vy), vr, Stroke::new(1.0, pal.wire));
                                    }

                                    let bot_rect = Rect::from_min_max(
                                        Pos2::new(prev_rect.left(), top_rect.bottom()),
                                        prev_rect.max,
                                    );
                                    p.line_segment(
                                        [Pos2::new(bot_rect.left(), bot_rect.top()), Pos2::new(bot_rect.right(), bot_rect.top())],
                                        Stroke::new(1.2, pal.border),
                                    );
                                    p.text(
                                        Pos2::new(bot_rect.left() + 8.0, bot_rect.top() + 12.0),
                                        egui::Align2::LEFT_CENTER,
                                        "Stackup Side View",
                                        FontId::proportional(11.0),
                                        pal.text_muted,
                                    );

                                    let z_max = est.z_pwr_m.max(est.z_gnd_m).max(1e-4);
                                    let z_top_y = bot_rect.top() + 34.0;
                                    let z_scale = (bot_rect.height() - 52.0) / z_max as f32;
                                    let y_pwr = z_top_y + (est.z_pwr_m as f32) * z_scale;
                                    let y_gnd = z_top_y + (est.z_gnd_m as f32) * z_scale;

                                    p.line_segment(
                                        [Pos2::new(bot_rect.left() + 20.0, z_top_y), Pos2::new(bot_rect.right() - 20.0, z_top_y)],
                                        Stroke::new(2.0, pal.wire),
                                    );
                                    p.line_segment(
                                        [Pos2::new(bot_rect.left() + 20.0, y_pwr), Pos2::new(bot_rect.right() - 20.0, y_pwr)],
                                        Stroke::new(2.5, Color32::from_rgb(225, 70, 55)),
                                    );
                                    p.text(
                                        Pos2::new(bot_rect.right() - 22.0, y_pwr - 9.0),
                                        egui::Align2::RIGHT_CENTER,
                                        format!("PWR ({:.2}mm)", est.z_pwr_m * 1e3),
                                        FontId::proportional(10.0),
                                        Color32::from_rgb(225, 90, 75),
                                    );
                                    p.line_segment(
                                        [Pos2::new(bot_rect.left() + 20.0, y_gnd), Pos2::new(bot_rect.right() - 20.0, y_gnd)],
                                        Stroke::new(2.5, Color32::from_rgb(50, 145, 235)),
                                    );
                                    p.text(
                                        Pos2::new(bot_rect.right() - 22.0, y_gnd - 9.0),
                                        egui::Align2::RIGHT_CENTER,
                                        format!("GND ({:.2}mm)", est.z_gnd_m * 1e3),
                                        FontId::proportional(10.0),
                                        Color32::from_rgb(70, 165, 245),
                                    );

                                    let x_vp = bot_rect.center().x - 36.0;
                                    let x_vg = bot_rect.center().x + 36.0;
                                    p.line_segment([Pos2::new(x_vp, z_top_y), Pos2::new(x_vp, y_pwr)], Stroke::new(4.0, Color32::from_rgb(225, 70, 55)));
                                    p.line_segment([Pos2::new(x_vg, z_top_y), Pos2::new(x_vg, y_gnd)], Stroke::new(4.0, Color32::from_rgb(50, 145, 235)));
                                },
                            );
                        });
                    });
            });

        self.lmount_popup.open = is_open;

        if let Some((bank_idx, val_h)) = apply_to_bank {
            self.params.banks[bank_idx].lmount_henries = val_h;
            self.bank_strs[bank_idx].lmount = format_si(val_h);
            self.run_ac_sim(true, true);
            self.status_msg = format!(
                "Applied estimated Lmount ({}) to {}.",
                format_si(val_h),
                self.params.banks[bank_idx].name
            );
        }
    }

    fn draw_derating_popup(&mut self, ctx: &egui::Context, pal: &Palette) {
        if !self.derating_popup.open {
            return;
        }
        let mut is_open = self.derating_popup.open;
        let mut apply_to_bank: Option<(usize, f64)> = None;

        let screen = ctx.screen_rect();
        let max_w = (screen.width() - 32.0).max(380.0);
        let max_h = (screen.height() - 48.0).max(340.0);
        let def_w = 435.0_f32.min(max_w);
        let def_h = 405.0_f32.min(max_h);
        let def_pos = Pos2::new(
            (screen.center().x - def_w * 0.5).max(screen.left() + 12.0),
            (screen.center().y - def_h * 0.5).max(screen.top() + 20.0),
        );

        egui::Window::new("DC Bias & Temperature Derating")
            .open(&mut is_open)
            .collapsible(false)
            .resizable(true)
            .constrain_to(screen)
            .default_pos(def_pos)
            .default_size(Vec2::new(def_w, def_h))
            .max_size(Vec2::new(max_w, max_h))
            .show(ctx, |ui| {
                egui::ScrollArea::both()
                    .id_salt("derating_popup_scroll")
                    .auto_shrink([false, false])
                    .show(ui, |ui| {
                        let mut changed = false;

                        ui.label(RichText::new("Capacitor Type & Operating Conditions").strong().color(pal.accent));
                        draw_h_divider(ui, pal.divider);

                        ui.horizontal(|ui| {
                            ui.label("Dielectric / Type:");
                            for dt in [
                                CapDielectric::X5R,
                                CapDielectric::X7R,
                                CapDielectric::Tant,
                                CapDielectric::Poly,
                            ] {
                                if ui.radio_value(&mut self.derating_popup.cfg.cap_type, dt, dt.label()).changed() {
                                    changed = true;
                                }
                            }
                        });

                        ui.add_space(4.0);
                        egui::Grid::new("derating_grid")
                            .num_columns(2)
                            .spacing([12.0, 5.0])
                            .show(ui, |ui| {
                                ui.label("Package Size:");
                                egui::ComboBox::from_id_salt("derate_pkg_combo")
                                    .width(120.0)
                                    .selected_text(self.derating_popup.cfg.package.label())
                                    .show_ui(ui, |ui| {
                                        for pkg in [
                                            CapPackage::S0201,
                                            CapPackage::S0402,
                                            CapPackage::S0603,
                                            CapPackage::S0805,
                                            CapPackage::S1206,
                                            CapPackage::Bulk,
                                        ] {
                                            if ui.selectable_value(&mut self.derating_popup.cfg.package, pkg, pkg.label()).changed() {
                                                changed = true;
                                            }
                                        }
                                    });
                                ui.end_row();

                                ui.label("Nominal Capacitance (F):");
                                changed |= ui.add(egui::TextEdit::singleline(&mut self.derating_popup.nom_c_str).desired_width(90.0)).changed();
                                ui.end_row();

                                ui.label("Voltage Rating [V]:");
                                changed |= ui.add(egui::TextEdit::singleline(&mut self.derating_popup.v_rated_str).desired_width(90.0)).changed();
                                ui.end_row();

                                ui.label("Rail Voltage in Design [V]:");
                                changed |= ui.add(egui::TextEdit::singleline(&mut self.derating_popup.v_rail_str).desired_width(90.0)).changed();
                                ui.end_row();

                                ui.label("Board Temperature [C]:");
                                changed |= ui.add(egui::TextEdit::singleline(&mut self.derating_popup.board_temp_str).desired_width(90.0)).changed();
                                ui.end_row();

                                ui.label("Additional Voltage Derating [%]:");
                                changed |= ui.add(egui::TextEdit::singleline(&mut self.derating_popup.add_derate_str).desired_width(90.0)).changed();
                                ui.end_row();
                            });

                        if changed {
                            self.derating_popup.recompute();
                        }

                        ui.add_space(6.0);
                        let res = self.derating_popup.last_res.clone();
                        let v_col = if res.pass_voltage { pal.pass_color } else { pal.fail_color };

                        egui::Frame::group(ui.style())
                            .fill(pal.bg_app)
                            .stroke(Stroke::new(1.2, pal.divider))
                            .inner_margin(8.0)
                            .show(ui, |ui| {
                                ui.set_width((def_w - 32.0).max(260.0));
                                ui.label(
                                    RichText::new(format!(
                                        "Derated Capacitance = {}F ({:.1}% of nominal)",
                                        format_si(res.derated_c_farads),
                                        res.retention_pct
                                    ))
                                    .strong()
                                    .size(14.5)
                                    .color(pal.accent),
                                );
                                ui.label(
                                    RichText::new(format!(
                                        "Derated Voltage Rating = {:.2} V | Stress = {:.1}% ({})",
                                        res.derated_v_rating,
                                        res.stress_pct,
                                        if res.pass_voltage { "PASS" } else { "FAIL" }
                                    ))
                                    .strong()
                                    .color(v_col),
                                );
                                ui.label(
                                    RichText::new(format!(
                                        "Tmax = {:.0} C | Capsize Factor = {:.1}",
                                        res.t2_c, res.capsize
                                    ))
                                    .size(11.5)
                                    .color(pal.text_muted),
                                );

                                ui.add_space(6.0);
                                ui.horizontal(|ui| {
                                    ui.label("Target Bank:");
                                    let prev_idx = self.derating_popup.target_bank_idx;
                                    egui::ComboBox::from_id_salt("derate_bank_combo")
                                        .width(96.0)
                                        .selected_text(self.params.banks[self.derating_popup.target_bank_idx].name)
                                        .show_ui(ui, |ui| {
                                            for (idx, b) in self.params.banks.iter().enumerate() {
                                                ui.selectable_value(&mut self.derating_popup.target_bank_idx, idx, b.name);
                                            }
                                        });
                                    if self.derating_popup.target_bank_idx != prev_idx {
                                        let b = &self.params.banks[self.derating_popup.target_bank_idx];
                                        self.derating_popup.pull_from_bank(b);
                                    }
                                    if ui.button(RichText::new("Apply to Bank").strong()).clicked() {
                                        apply_to_bank = Some((
                                            self.derating_popup.target_bank_idx,
                                            self.derating_popup.last_res.derated_c_farads,
                                        ));
                                    }
                                });
                            });
                    });
            });

        self.derating_popup.open = is_open;

        if let Some((bank_idx, derated_c)) = apply_to_bank {
            self.params.banks[bank_idx].c_farads = derated_c;
            self.bank_strs[bank_idx].c = format_si(derated_c);
            self.run_ac_sim(true, true);
            self.status_msg = format!(
                "Applied derated capacitance ({}F) to {}.",
                format_si(derated_c),
                self.params.banks[bank_idx].name
            );
        }
    }
}

impl eframe::App for PdnApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        self.poll_background(ctx);
        let pal = Palette::for_theme(self.effective_is_light());

        egui::CentralPanel::default()
            .frame(egui::Frame::central_panel(&ctx.style()).fill(pal.bg_app).inner_margin(8.0))
            .show(ctx, |ui| {
                self.draw_header(ui, &pal);
                ui.add_space(4.0);

                self.draw_schematic(ui, &pal);
                ui.add_space(6.0);

                self.draw_parameters_and_controls(ui, &pal);
                ui.add_space(6.0);

                let total_w = ui.available_width().max(420.0);
                let avail_h = ui.available_height().max(220.0);
                let gap = 8.0;
                let left_w = ((total_w - gap) / 3.0).floor().max(180.0);
                let right_w = (total_w - gap - left_w).max(220.0);

                ui.horizontal_top(|ui| {
                    ui.allocate_ui_with_layout(
                        Vec2::new(left_w, avail_h),
                        egui::Layout::top_down(egui::Align::Min),
                        |ui| {
                            ui.set_min_size(Vec2::new(left_w, avail_h));
                            ui.set_max_size(Vec2::new(left_w, avail_h));
                            self.draw_metrics_panel(ui, &pal, left_w, avail_h);
                        },
                    );
                    ui.add_space(gap);
                    ui.allocate_ui_with_layout(
                        Vec2::new(right_w, avail_h),
                        egui::Layout::top_down(egui::Align::Min),
                        |ui| {
                            ui.set_min_size(Vec2::new(right_w, avail_h));
                            ui.set_max_size(Vec2::new(right_w, avail_h));
                            self.draw_impedance_plot(ui, &pal, right_w, avail_h);
                        },
                    );
                });
            });

        self.draw_lmount_popup(ctx, &pal);
        self.draw_derating_popup(ctx, &pal);
    }
}

fn draw_v_divider(ui: &mut egui::Ui, color: Color32, height: f32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::new(6.0, height), Sense::hover());
    let x = rect.center().x;
    ui.painter().line_segment(
        [Pos2::new(x, rect.top() + 1.0), Pos2::new(x, rect.bottom() - 1.0)],
        Stroke::new(1.5, color),
    );
}

fn draw_h_divider(ui: &mut egui::Ui, color: Color32) {
    let w = ui.available_width().max(10.0);
    let (rect, _) = ui.allocate_exact_size(Vec2::new(w, 6.0), Sense::hover());
    let y = rect.center().y;
    ui.painter().line_segment(
        [Pos2::new(rect.left(), y), Pos2::new(rect.right(), y)],
        Stroke::new(1.5, color),
    );
}

fn draw_gnd(p: &egui::Painter, top: Pos2, stroke: Stroke) {
    p.line_segment([Pos2::new(top.x - 9.0, top.y), Pos2::new(top.x + 9.0, top.y)], stroke);
    p.line_segment([Pos2::new(top.x - 5.5, top.y + 4.0), Pos2::new(top.x + 5.5, top.y + 4.0)], stroke);
    p.line_segment([Pos2::new(top.x - 2.0, top.y + 8.0), Pos2::new(top.x + 2.0, top.y + 8.0)], stroke);
}

fn truncate_str(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max_chars.saturating_sub(2)).collect();
        out.push_str("..");
        out
    }
}
'@ | Set-Content -Path (Join-Path $SrcDir "ui.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 12. src/main.rs (Maximized + Embedded pdna.ico Window Icon)
# -----------------------------------------------------------------------------
@'
#![windows_subsystem = "windows"]

mod derating;
mod lmount;
mod model;
mod opt;
mod rogue;
mod solver;
mod spar;
mod tolerance;
mod ui;

use eframe::egui;
use ui::PdnApp;

#[cfg(has_pdna_ico)]
fn load_app_icon() -> Option<egui::IconData> {
    let bytes = include_bytes!("../pdna.ico");
    let img = image::load_from_memory_with_format(bytes, image::ImageFormat::Ico).ok()?;
    let rgba = img.to_rgba8();
    let (w, h) = rgba.dimensions();
    Some(egui::IconData {
        rgba: rgba.into_raw(),
        width: w,
        height: h,
    })
}

#[cfg(not(has_pdna_ico))]
fn load_app_icon() -> Option<egui::IconData> {
    None
}

fn main() -> eframe::Result<()> {
    let mut viewport = egui::ViewportBuilder::default()
        .with_title("PDN Analyzer v1.0")
        .with_maximized(true)
        .with_min_inner_size([960.0, 640.0]);

    if let Some(icon) = load_app_icon() {
        viewport = viewport.with_icon(std::sync::Arc::new(icon));
    }

    let options = eframe::NativeOptions {
        viewport,
        ..Default::default()
    };

    eframe::run_native(
        "PDN Analyzer v1.0",
        options,
        Box::new(|cc| Ok(Box::new(PdnApp::new(cc)))),
    )
}
'@ | Set-Content -Path (Join-Path $SrcDir "main.rs") -Encoding ASCII

# -----------------------------------------------------------------------------
# 13. Check Cargo & Compile Release EXE
# -----------------------------------------------------------------------------
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host "Rust (cargo) not found in PATH." -ForegroundColor Red
    Write-Host "Install Rust on Windows 11 with: winget install Rustlang.Rustup" -ForegroundColor Yellow
    exit 1
}

Push-Location $ProjectDir
try {
    Write-Host "=== Compiling Portable Release EXE ===" -ForegroundColor Cyan
    cargo build --release
    if ($LASTEXITCODE -ne 0) {
        throw "Cargo build failed."
    }

    $BuiltExe = Join-Path $ProjectDir "target\release\pdn_analyzer.exe"
    $OutExe   = Join-Path $PSScriptRoot "pdn_analyzer.exe"
    Copy-Item -Force $BuiltExe $OutExe

    Write-Host "=== Build Complete! ===" -ForegroundColor Green
    Write-Host "Portable Windows 11 EXE: $OutExe" -ForegroundColor Green
    Start-Process $OutExe
}
finally {
    Pop-Location
}
