use crate::{
    config::Policy,
    error::{Error, Result},
    gpu::GpuFans,
    sysfs::Hwmon,
};

pub struct FanSnapshot {
    pub id: String,
    pub label: String,
    pub kind: FanKind,
    pub mode: FanMode,
    pub percent: u8,
    pub minimum_percent: u8,
    /// `None` when nothing measures this fan's speed.
    pub rpm: Option<u32>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FanMode {
    Auto,
    Manual,
}

impl FanMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Manual => "manual",
        }
    }
}

/// What a fan cools, so the shell can draw it as such.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FanKind {
    Board,
    Gpu,
}

impl FanKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Board => "board",
            Self::Gpu => "gpu",
        }
    }
}

/// Every fan in reach and what each part could not report.
pub struct Status {
    pub fans: Vec<FanSnapshot>,
    pub problem: Option<Error>,
}

/// Every fan the helper drives: hwmon PWM channels and, when NVML was given, NVIDIA GPU fans. One
/// thermal guard covers both, so a critical reading on any sensor returns every fan to auto. Either
/// part may be missing: a machine whose hwmon offers nothing to control still gets its GPU fans.
pub struct Controller {
    hwmon: Hwmon,
    gpu: Option<GpuFans>,
}

impl Controller {
    pub fn new(hwmon: Hwmon, gpu: Option<GpuFans>) -> Self {
        Self { hwmon, gpu }
    }

    pub fn policy(&self) -> &Policy {
        self.hwmon.policy()
    }

    /// Whether hwmon takes part. With GPU fans present, hwmon that finds nothing to control (or no
    /// sensor to guard it) is left out rather than making the GPU unavailable; without them its
    /// failure is the whole answer, as before.
    fn hwmon_in_play(&self) -> bool {
        self.gpu.is_none() || self.hwmon.present()
    }

    pub fn available(&self) -> Result<()> {
        let Some(gpu) = &self.gpu else {
            return self.hwmon.available();
        };
        if let Err(error) = self.hwmon.available() {
            eprintln!("warning: hwmon fan control is not available: {error}");
        }
        gpu.check_thermals(true)
    }

    pub fn ensure_thermally_safe(&self) -> Result<()> {
        if self.hwmon_in_play() {
            self.hwmon.ensure_thermally_safe()?;
        }
        match &self.gpu {
            Some(gpu) => gpu.check_thermals(false),
            None => Ok(()),
        }
    }

    pub fn status(&self) -> Status {
        let mut problem = None;
        let mut fans = self.hwmon.snapshots().unwrap_or_else(|error| {
            problem = Some(error);
            Vec::new()
        });
        if let Some(gpu) = &self.gpu {
            match gpu.snapshots() {
                Ok(more) => fans.extend(more),
                Err(error) => {
                    problem.get_or_insert(error);
                }
            }
        }
        Status { fans, problem }
    }

    pub fn set_percent(&self, fan_id: &str, percent: u8) -> Result<u8> {
        if percent > 100 {
            return Err(Error::request("fan percentage must be between 0 and 100"));
        }
        match self.gpu.as_ref().filter(|gpu| gpu.has(fan_id)) {
            Some(gpu) => {
                self.ensure_thermally_safe()?;
                gpu.set_percent(fan_id, percent)
            }
            None => {
                if let Some(gpu) = &self.gpu {
                    gpu.check_thermals(false)?;
                }
                self.hwmon.set_percent(fan_id, percent)
            }
        }
    }

    pub fn restore_fan(&self, fan_id: &str) -> Result<()> {
        match self.gpu.as_ref().filter(|gpu| gpu.has(fan_id)) {
            Some(gpu) => gpu.restore_fan(fan_id),
            None => self.hwmon.restore_fan(fan_id),
        }
    }

    pub fn restore_all(&self) -> Result<()> {
        let hwmon = if self.hwmon_in_play() {
            self.hwmon.restore_all()
        } else {
            Ok(())
        };
        let gpu = self.gpu.as_ref().map_or(Ok(()), GpuFans::restore_all);
        hwmon.and(gpu)
    }

    pub fn restore_all_best_effort(&self) {
        if let Err(error) = self.restore_all() {
            eprintln!("error: failed to restore every fan to safe control: {error}");
        }
    }
}
