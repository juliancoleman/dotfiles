use std::{
    collections::BTreeSet,
    sync::{Mutex, MutexGuard},
};

use crate::{
    config::Policy,
    controller::{FanKind, FanMode, FanSnapshot},
    error::{Error, Result},
};

/// What the helper asks of a GPU driver: NVML in service, a fake in tests. GPUs and their fans are
/// zero-based indices; speeds are percentages of the fan's rated speed, temperatures whole °C.
pub trait GpuDriver: Send + Sync {
    fn gpus(&self) -> u32;
    fn fans(&self, gpu: u32) -> Result<u32>;
    /// The lowest and highest speed the driver lets a fan be set to.
    fn speed_range(&self, gpu: u32) -> Result<(u32, u32)>;
    fn temperature(&self, gpu: u32) -> Result<u32>;
    /// The temperature at which the GPU starts slowing itself down, if the driver says.
    fn slowdown_temperature(&self, gpu: u32) -> Option<u32>;
    /// The speed the fan is being driven at now.
    fn speed(&self, gpu: u32, fan: u32) -> Result<u32>;
    /// The speed the fan is heading for: the setpoint while manual.
    fn target_speed(&self, gpu: u32, fan: u32) -> Result<u32>;
    fn rpm(&self, gpu: u32, fan: u32) -> Option<u32>;
    /// Whether the fan is under manual control, if the driver can say.
    fn manual(&self, gpu: u32, fan: u32) -> Option<bool>;
    /// Manual control at `percent`.
    fn set_speed(&self, gpu: u32, fan: u32, percent: u32) -> Result<()>;
    /// Back to the driver's own curve.
    fn set_default(&self, gpu: u32, fan: u32) -> Result<()>;
}

struct GpuFan {
    id: String,
    label: String,
    gpu: u32,
    fan: u32,
    minimum_percent: u8,
    maximum_percent: u8,
}

struct GpuSensor {
    gpu: u32,
    warning: f64,
    critical: f64,
}

/// GPU fans with the same semantics as hwmon channels: auto unless set, and "auto" is the driver's
/// own curve, which `set_default` selects without anything to remember.
pub struct GpuFans {
    driver: Box<dyn GpuDriver>,
    fans: Vec<GpuFan>,
    sensors: Vec<GpuSensor>,
    /// Fans this process set, for drivers that cannot report a fan's control policy.
    manual: Mutex<BTreeSet<String>>,
}

impl GpuFans {
    /// Every GPU with fans the driver lets us set. Each GPU's own temperature guards manual control,
    /// at the policy's thresholds or the GPU's slowdown temperature, whichever comes first.
    pub fn discover(driver: Box<dyn GpuDriver>, policy: &Policy) -> Result<Self> {
        let mut found = Vec::new();
        for gpu in 0..driver.gpus() {
            let fans = match driver.fans(gpu) {
                Ok(0) => continue,
                Ok(fans) => fans,
                Err(error) => {
                    eprintln!("discovery: skipping GPU {gpu} ({error})");
                    continue;
                }
            };
            let (minimum, maximum) = driver.speed_range(gpu)?;
            found.push((gpu, fans, minimum, maximum));
        }

        let several_gpus = found.len() > 1;
        let mut fans = Vec::new();
        let mut sensors = Vec::new();
        for (gpu, count, minimum, maximum) in found {
            let maximum_percent = maximum.min(100) as u8;
            let minimum_percent = (minimum.min(100) as u8)
                .max(policy.default_minimum_percent)
                .min(maximum_percent);
            for fan in 0..count {
                let label = match (several_gpus, count > 1) {
                    (false, false) => "GPU".to_owned(),
                    (false, true) => format!("GPU fan {}", fan + 1),
                    (true, false) => format!("GPU {}", gpu + 1),
                    (true, true) => format!("GPU {} fan {}", gpu + 1, fan + 1),
                };
                fans.push(GpuFan {
                    id: format!("nvidia{gpu}:fan{fan}"),
                    label,
                    gpu,
                    fan,
                    minimum_percent,
                    maximum_percent,
                });
            }
            let slowdown = driver.slowdown_temperature(gpu).map(f64::from);
            sensors.push(GpuSensor {
                gpu,
                warning: policy.thermal.warning_celsius,
                critical: slowdown.map_or(policy.thermal.critical_celsius, |slowdown| {
                    slowdown.min(policy.thermal.critical_celsius)
                }),
            });
        }
        if fans.is_empty() {
            return Err(Error::unavailable("no GPU reports a fan it lets us set"));
        }
        Ok(Self {
            driver,
            fans,
            sensors,
            manual: Mutex::new(BTreeSet::new()),
        })
    }

    pub fn has(&self, fan_id: &str) -> bool {
        self.fans.iter().any(|fan| fan.id == fan_id)
    }

    pub fn check_thermals(&self, log_warning: bool) -> Result<()> {
        for sensor in &self.sensors {
            let celsius = self.driver.temperature(sensor.gpu).map_err(|error| {
                Error::thermal(format!(
                    "GPU {} temperature is unreadable: {error}",
                    sensor.gpu
                ))
            })?;
            if celsius > 150 {
                return Err(Error::thermal(format!(
                    "GPU {} returned an out-of-range temperature",
                    sensor.gpu
                )));
            }
            let celsius = f64::from(celsius);
            if celsius >= sensor.critical {
                return Err(Error::thermal(format!(
                    "GPU {} is at {celsius} °C (critical threshold {} °C)",
                    sensor.gpu, sensor.critical
                )));
            }
            if log_warning && celsius >= sensor.warning {
                eprintln!(
                    "warning: GPU {} is at {celsius} °C (warning threshold {} °C)",
                    sensor.gpu, sensor.warning
                );
            }
        }
        Ok(())
    }

    pub fn snapshots(&self) -> Result<Vec<FanSnapshot>> {
        let tracked = self.lock();
        let mut snapshots = Vec::with_capacity(self.fans.len());
        for fan in &self.fans {
            let manual = self
                .driver
                .manual(fan.gpu, fan.fan)
                .unwrap_or_else(|| tracked.contains(&fan.id));
            let speed = if manual {
                self.driver
                    .target_speed(fan.gpu, fan.fan)
                    .or_else(|_| self.driver.speed(fan.gpu, fan.fan))?
            } else {
                self.driver.speed(fan.gpu, fan.fan)?
            };
            snapshots.push(FanSnapshot {
                id: fan.id.clone(),
                label: fan.label.clone(),
                kind: FanKind::Gpu,
                mode: if manual {
                    FanMode::Manual
                } else {
                    FanMode::Auto
                },
                // NVML may report a little over 100 %: the fan's rated speed is not its limit.
                percent: speed.min(100) as u8,
                minimum_percent: fan.minimum_percent,
                rpm: self.driver.rpm(fan.gpu, fan.fan),
            });
        }
        Ok(snapshots)
    }

    pub fn set_percent(&self, fan_id: &str, percent: u8) -> Result<u8> {
        let fan = self.find(fan_id)?;
        let percent = percent.clamp(fan.minimum_percent, fan.maximum_percent);
        let mut tracked = self.lock();
        if let Err(error) = self.driver.set_speed(fan.gpu, fan.fan, u32::from(percent)) {
            if let Err(restore) = self.restore(fan, &mut tracked) {
                eprintln!("error: cannot return {} to auto: {restore}", fan.id);
            }
            return Err(error);
        }
        tracked.insert(fan.id.clone());
        Ok(percent)
    }

    pub fn restore_fan(&self, fan_id: &str) -> Result<()> {
        let fan = self.find(fan_id)?;
        self.restore(fan, &mut self.lock())
    }

    pub fn restore_all(&self) -> Result<()> {
        let mut tracked = self.lock();
        let mut first_error = None;
        for fan in &self.fans {
            if let Err(error) = self.restore(fan, &mut tracked) {
                first_error.get_or_insert(error);
            }
        }
        first_error.map_or(Ok(()), Err)
    }

    /// The driver's curve; if it refuses, the fan is left at its highest speed, as a hwmon channel is.
    fn restore(&self, fan: &GpuFan, tracked: &mut BTreeSet<String>) -> Result<()> {
        let result = self.driver.set_default(fan.gpu, fan.fan).and_then(|()| {
            match self.driver.manual(fan.gpu, fan.fan) {
                Some(true) => Err(Error::unavailable(format!(
                    "{} is still manual after selecting the default policy",
                    fan.id
                ))),
                _ => Ok(()),
            }
        });
        match result {
            Ok(()) => {
                tracked.remove(&fan.id);
                Ok(())
            }
            Err(error) => {
                eprintln!(
                    "error: cannot return {} to auto ({error}); holding it at full speed",
                    fan.id
                );
                self.driver
                    .set_speed(fan.gpu, fan.fan, u32::from(fan.maximum_percent))
            }
        }
    }

    fn find(&self, fan_id: &str) -> Result<&GpuFan> {
        self.fans
            .iter()
            .find(|fan| fan.id == fan_id)
            .ok_or_else(|| Error::request(format!("unknown fan {fan_id}")))
    }

    fn lock(&self) -> MutexGuard<'_, BTreeSet<String>> {
        self.manual
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use std::sync::{Arc, Mutex};

    use super::{GpuDriver, GpuFans};
    use crate::{
        config::{parse, tests::discovery_json},
        controller::FanMode,
        error::{Error, Result},
    };

    /// One GPU whose fans move straight to whatever they are set to.
    #[derive(Clone)]
    pub struct FakeGpu {
        state: Arc<Mutex<FakeState>>,
    }

    pub struct FakeState {
        pub fans: Vec<FakeFan>,
        pub temperature: u32,
        pub slowdown: Option<u32>,
        pub reports_policy: bool,
        pub refuses_default: bool,
    }

    #[derive(Clone, Copy)]
    pub struct FakeFan {
        pub speed: u32,
        pub target: u32,
        pub manual: bool,
    }

    impl FakeGpu {
        pub fn new(fans: usize) -> Self {
            let fan = FakeFan {
                speed: 33,
                target: 27,
                manual: false,
            };
            Self {
                state: Arc::new(Mutex::new(FakeState {
                    fans: vec![fan; fans],
                    temperature: 50,
                    slowdown: Some(96),
                    reports_policy: true,
                    refuses_default: false,
                })),
            }
        }

        pub fn state(&self) -> std::sync::MutexGuard<'_, FakeState> {
            self.state.lock().unwrap()
        }

        pub fn fan(&self, fan: usize) -> FakeFan {
            self.state().fans[fan]
        }

        pub fn fans(&self) -> GpuFans {
            GpuFans::discover(
                Box::new(self.clone()),
                &parse(discovery_json().as_bytes()).unwrap(),
            )
            .unwrap()
        }

        fn with_fan<T>(&self, fan: u32, f: impl FnOnce(&mut FakeFan) -> T) -> Result<T> {
            self.state()
                .fans
                .get_mut(fan as usize)
                .map(f)
                .ok_or_else(|| Error::unavailable("Invalid Argument"))
        }
    }

    impl GpuDriver for FakeGpu {
        fn gpus(&self) -> u32 {
            1
        }
        fn fans(&self, _: u32) -> Result<u32> {
            Ok(self.state().fans.len() as u32)
        }
        fn speed_range(&self, _: u32) -> Result<(u32, u32)> {
            Ok((27, 100))
        }
        fn temperature(&self, _: u32) -> Result<u32> {
            Ok(self.state().temperature)
        }
        fn slowdown_temperature(&self, _: u32) -> Option<u32> {
            self.state().slowdown
        }
        fn speed(&self, _: u32, fan: u32) -> Result<u32> {
            self.with_fan(fan, |fan| fan.speed)
        }
        fn target_speed(&self, _: u32, fan: u32) -> Result<u32> {
            self.with_fan(fan, |fan| fan.target)
        }
        fn rpm(&self, _: u32, fan: u32) -> Option<u32> {
            self.with_fan(fan, |fan| fan.speed * 40).ok()
        }
        fn manual(&self, _: u32, fan: u32) -> Option<bool> {
            let reports = self.state().reports_policy;
            reports.then(|| self.with_fan(fan, |fan| fan.manual).ok())?
        }
        fn set_speed(&self, _: u32, fan: u32, percent: u32) -> Result<()> {
            self.with_fan(fan, |fan| {
                fan.manual = true;
                fan.speed = percent;
                fan.target = percent;
            })
        }
        fn set_default(&self, _: u32, fan: u32) -> Result<()> {
            if self.state().refuses_default {
                return Err(Error::unavailable("Insufficient Permissions"));
            }
            self.with_fan(fan, |fan| {
                fan.manual = false;
                fan.target = 27;
            })
        }
    }

    #[test]
    fn one_fan_is_called_gpu_and_starts_in_auto() {
        let gpu = FakeGpu::new(1);
        let snapshots = gpu.fans().snapshots().unwrap();
        assert_eq!(snapshots.len(), 1);
        assert_eq!(snapshots[0].id, "nvidia0:fan0");
        assert_eq!(snapshots[0].label, "GPU");
        assert_eq!(snapshots[0].mode, FanMode::Auto);
        // Auto shows the speed the driver drives, not its target.
        assert_eq!(snapshots[0].percent, 33);
        assert_eq!(snapshots[0].minimum_percent, 27);
        assert_eq!(snapshots[0].rpm, Some(1320));
    }

    #[test]
    fn several_fans_are_numbered() {
        let gpu = FakeGpu::new(2);
        let labels: Vec<_> = gpu
            .fans()
            .snapshots()
            .unwrap()
            .into_iter()
            .map(|fan| fan.label)
            .collect();
        assert_eq!(labels, ["GPU fan 1", "GPU fan 2"]);
    }

    #[test]
    fn set_is_clamped_to_the_driver_range_and_restore_returns_to_the_curve() {
        let gpu = FakeGpu::new(1);
        let fans = gpu.fans();
        assert_eq!(fans.set_percent("nvidia0:fan0", 10).unwrap(), 27);
        assert!(gpu.fan(0).manual);
        assert_eq!(gpu.fan(0).target, 27);
        assert_eq!(fans.set_percent("nvidia0:fan0", 60).unwrap(), 60);
        let snapshot = &fans.snapshots().unwrap()[0];
        assert_eq!(snapshot.mode, FanMode::Manual);
        assert_eq!(snapshot.percent, 60);
        fans.restore_all().unwrap();
        assert!(!gpu.fan(0).manual);
    }

    #[test]
    fn mode_is_tracked_when_the_driver_cannot_report_it() {
        let gpu = FakeGpu::new(1);
        gpu.state().reports_policy = false;
        let fans = gpu.fans();
        fans.set_percent("nvidia0:fan0", 50).unwrap();
        assert_eq!(fans.snapshots().unwrap()[0].mode, FanMode::Manual);
        fans.restore_fan("nvidia0:fan0").unwrap();
        assert_eq!(fans.snapshots().unwrap()[0].mode, FanMode::Auto);
    }

    #[test]
    fn a_refused_default_leaves_the_fan_at_full_speed() {
        let gpu = FakeGpu::new(1);
        let fans = gpu.fans();
        fans.set_percent("nvidia0:fan0", 40).unwrap();
        gpu.state().refuses_default = true;
        fans.restore_all().unwrap();
        assert_eq!(gpu.fan(0).target, 100);
    }

    #[test]
    fn the_slowdown_temperature_caps_the_critical_threshold() {
        // The policy says 90 °C; this GPU slows down at 80 °C, so 80 °C is critical.
        let gpu = FakeGpu::new(1);
        gpu.state().slowdown = Some(80);
        let fans = gpu.fans();
        gpu.state().temperature = 79;
        assert!(fans.check_thermals(false).is_ok());
        gpu.state().temperature = 80;
        assert!(fans.check_thermals(false).is_err());
    }

    #[test]
    fn a_gpu_without_fans_is_not_offered() {
        let gpu = FakeGpu::new(0);
        assert!(
            GpuFans::discover(Box::new(gpu), &parse(discovery_json().as_bytes()).unwrap()).is_err()
        );
    }
}
