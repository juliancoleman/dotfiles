use std::{
    ffi::{CStr, CString, c_char, c_int, c_uint, c_void},
    os::unix::ffi::OsStrExt,
    path::Path,
};

use crate::{
    error::{Error, Result},
    gpu::GpuDriver,
};

type Return = c_int;
type Device = *mut c_void;

const NVML_SUCCESS: Return = 0;
const NVML_TEMPERATURE_GPU: c_int = 0;
const NVML_TEMPERATURE_THRESHOLD_SLOWDOWN: c_int = 1;
const NVML_FAN_POLICY_MANUAL: c_uint = 1;

#[repr(C)]
struct FanSpeedInfo {
    version: c_uint,
    fan: c_uint,
    speed: c_uint,
}

/// `NVML_STRUCT_VERSION(FanSpeedInfo, 1)`: the struct's size with the version in the top byte.
const FAN_SPEED_INFO_V1: c_uint = size_of::<FanSpeedInfo>() as c_uint | (1 << 24);

/// The NVML calls the helper makes, as `nvml.h` declares them. The optional ones are missing from
/// older drivers; the fan reads more without them and controls the same.
struct Api {
    error_string: unsafe extern "C" fn(Return) -> *const c_char,
    num_fans: unsafe extern "C" fn(Device, *mut c_uint) -> Return,
    fan_speed: unsafe extern "C" fn(Device, c_uint, *mut c_uint) -> Return,
    target_fan_speed: Option<unsafe extern "C" fn(Device, c_uint, *mut c_uint) -> Return>,
    fan_speed_rpm: Option<unsafe extern "C" fn(Device, *mut FanSpeedInfo) -> Return>,
    fan_control_policy: Option<unsafe extern "C" fn(Device, c_uint, *mut c_uint) -> Return>,
    min_max_fan_speed: unsafe extern "C" fn(Device, *mut c_uint, *mut c_uint) -> Return,
    temperature: unsafe extern "C" fn(Device, c_int, *mut c_uint) -> Return,
    temperature_threshold: Option<unsafe extern "C" fn(Device, c_int, *mut c_uint) -> Return>,
    set_fan_speed: unsafe extern "C" fn(Device, c_uint, c_uint) -> Return,
    set_default_fan_speed: unsafe extern "C" fn(Device, c_uint) -> Return,
}

/// NVIDIA's management library, loaded at run time from the path the unit names, so the helper
/// builds and runs the same on machines without the driver. It stays loaded and initialized for
/// the life of the process.
pub struct Nvml {
    api: Api,
    devices: Vec<Device>,
}

// SAFETY: device handles are opaque tokens valid until nvmlShutdown, which is never called, and
// "NVML is thread-safe so it is safe to make simultaneous NVML calls from multiple threads" (nvml.h).
unsafe impl Send for Nvml {}
unsafe impl Sync for Nvml {}

impl Nvml {
    pub fn open(path: &Path) -> Result<Self> {
        let name = CString::new(path.as_os_str().as_bytes())
            .map_err(|_| Error::usage("the NVML path contains a NUL byte"))?;
        // SAFETY: loading runs the library's initializers; it is the driver's own NVML, from the
        // root-owned path the unit gives.
        let library = unsafe { libc::dlopen(name.as_ptr(), libc::RTLD_NOW | libc::RTLD_LOCAL) };
        if library.is_null() {
            // SAFETY: dlerror describes the dlopen that just failed on this thread.
            let reason = unsafe { CStr::from_ptr(libc::dlerror()) };
            return Err(Error::unavailable(format!(
                "cannot load {}: {}",
                path.display(),
                reason.to_string_lossy()
            )));
        }

        // SAFETY (every `symbol` below): each type is the signature nvml.h declares for that name.
        let api = unsafe {
            Api {
                error_string: symbol(library, c"nvmlErrorString")?,
                num_fans: symbol(library, c"nvmlDeviceGetNumFans")?,
                fan_speed: symbol(library, c"nvmlDeviceGetFanSpeed_v2")?,
                target_fan_speed: symbol(library, c"nvmlDeviceGetTargetFanSpeed").ok(),
                fan_speed_rpm: symbol(library, c"nvmlDeviceGetFanSpeedRPM").ok(),
                fan_control_policy: symbol(library, c"nvmlDeviceGetFanControlPolicy_v2").ok(),
                min_max_fan_speed: symbol(library, c"nvmlDeviceGetMinMaxFanSpeed")?,
                temperature: symbol(library, c"nvmlDeviceGetTemperature")?,
                temperature_threshold: symbol(library, c"nvmlDeviceGetTemperatureThreshold").ok(),
                set_fan_speed: symbol(library, c"nvmlDeviceSetFanSpeed_v2")?,
                set_default_fan_speed: symbol(library, c"nvmlDeviceSetDefaultFanSpeed_v2")?,
            }
        };
        let (init, count, handle) = unsafe {
            (
                symbol::<unsafe extern "C" fn() -> Return>(library, c"nvmlInit_v2")?,
                symbol::<unsafe extern "C" fn(*mut c_uint) -> Return>(
                    library,
                    c"nvmlDeviceGetCount_v2",
                )?,
                symbol::<unsafe extern "C" fn(c_uint, *mut Device) -> Return>(
                    library,
                    c"nvmlDeviceGetHandleByIndex_v2",
                )?,
            )
        };

        admin::lower();
        let mut nvml = Self {
            api,
            devices: Vec::new(),
        };
        // SAFETY: plain NVML calls with valid out-pointers.
        nvml.check("nvmlInit_v2", unsafe { init() })?;
        let mut devices = 0;
        nvml.check("nvmlDeviceGetCount_v2", unsafe { count(&mut devices) })?;
        for index in 0..devices {
            let mut device = std::ptr::null_mut();
            nvml.check("nvmlDeviceGetHandleByIndex_v2", unsafe {
                handle(index, &mut device)
            })?;
            nvml.devices.push(device);
        }
        Ok(nvml)
    }

    fn check(&self, call: &str, code: Return) -> Result<()> {
        if code == NVML_SUCCESS {
            return Ok(());
        }
        // SAFETY: nvmlErrorString returns a static string for any code.
        let message = unsafe { (self.api.error_string)(code) };
        let message = if message.is_null() {
            format!("error {code}")
        } else {
            unsafe { CStr::from_ptr(message) }
                .to_string_lossy()
                .into_owned()
        };
        Err(Error::unavailable(format!("{call}: {message}")))
    }

    fn device(&self, gpu: u32) -> Result<Device> {
        self.devices
            .get(gpu as usize)
            .copied()
            .ok_or_else(|| Error::request(format!("no GPU {gpu}")))
    }

    /// One value from a per-fan getter.
    fn fan_value(
        &self,
        call: &str,
        getter: unsafe extern "C" fn(Device, c_uint, *mut c_uint) -> Return,
        gpu: u32,
        fan: u32,
    ) -> Result<u32> {
        let device = self.device(gpu)?;
        let mut value = 0;
        // SAFETY: a handle from nvmlDeviceGetHandleByIndex_v2 and a valid out-pointer.
        self.check(call, unsafe { getter(device, fan, &mut value) })?;
        Ok(value)
    }
}

impl GpuDriver for Nvml {
    fn gpus(&self) -> u32 {
        self.devices.len() as u32
    }

    fn fans(&self, gpu: u32) -> Result<u32> {
        let device = self.device(gpu)?;
        let mut fans = 0;
        // SAFETY: as in `fan_value`.
        self.check("nvmlDeviceGetNumFans", unsafe {
            (self.api.num_fans)(device, &mut fans)
        })?;
        Ok(fans)
    }

    fn speed_range(&self, gpu: u32) -> Result<(u32, u32)> {
        let device = self.device(gpu)?;
        let (mut minimum, mut maximum) = (0, 0);
        // SAFETY: as in `fan_value`.
        self.check("nvmlDeviceGetMinMaxFanSpeed", unsafe {
            (self.api.min_max_fan_speed)(device, &mut minimum, &mut maximum)
        })?;
        Ok((minimum, maximum))
    }

    fn temperature(&self, gpu: u32) -> Result<u32> {
        let device = self.device(gpu)?;
        let mut celsius = 0;
        // SAFETY: as in `fan_value`.
        self.check("nvmlDeviceGetTemperature", unsafe {
            (self.api.temperature)(device, NVML_TEMPERATURE_GPU, &mut celsius)
        })?;
        Ok(celsius)
    }

    fn slowdown_temperature(&self, gpu: u32) -> Option<u32> {
        let getter = self.api.temperature_threshold?;
        let device = self.device(gpu).ok()?;
        let mut celsius = 0;
        // SAFETY: as in `fan_value`.
        let code = unsafe { getter(device, NVML_TEMPERATURE_THRESHOLD_SLOWDOWN, &mut celsius) };
        (code == NVML_SUCCESS && celsius > 0).then_some(celsius)
    }

    fn speed(&self, gpu: u32, fan: u32) -> Result<u32> {
        self.fan_value("nvmlDeviceGetFanSpeed_v2", self.api.fan_speed, gpu, fan)
    }

    fn target_speed(&self, gpu: u32, fan: u32) -> Result<u32> {
        let getter = self
            .api
            .target_fan_speed
            .ok_or_else(|| Error::unavailable("this driver has no nvmlDeviceGetTargetFanSpeed"))?;
        self.fan_value("nvmlDeviceGetTargetFanSpeed", getter, gpu, fan)
    }

    fn rpm(&self, gpu: u32, fan: u32) -> Option<u32> {
        let getter = self.api.fan_speed_rpm?;
        let device = self.device(gpu).ok()?;
        let mut info = FanSpeedInfo {
            version: FAN_SPEED_INFO_V1,
            fan,
            speed: 0,
        };
        // SAFETY: a versioned struct the size its version says.
        (unsafe { getter(device, &mut info) } == NVML_SUCCESS).then_some(info.speed)
    }

    fn manual(&self, gpu: u32, fan: u32) -> Option<bool> {
        let getter = self.api.fan_control_policy?;
        self.fan_value("nvmlDeviceGetFanControlPolicy_v2", getter, gpu, fan)
            .ok()
            .map(|policy| policy == NVML_FAN_POLICY_MANUAL)
    }

    fn set_speed(&self, gpu: u32, fan: u32, percent: u32) -> Result<()> {
        let device = self.device(gpu)?;
        // SAFETY: as in `fan_value`.
        let code = admin::raised(|| unsafe { (self.api.set_fan_speed)(device, fan, percent) });
        self.check("nvmlDeviceSetFanSpeed_v2", code)
    }

    fn set_default(&self, gpu: u32, fan: u32) -> Result<()> {
        let device = self.device(gpu)?;
        // SAFETY: as in `fan_value`.
        let code = admin::raised(|| unsafe { (self.api.set_default_fan_speed)(device, fan) });
        self.check("nvmlDeviceSetDefaultFanSpeed_v2", code)
    }
}

/// # Safety
/// `F` must be the function pointer type the library's `name` has.
unsafe fn symbol<F: Copy>(library: *mut c_void, name: &CStr) -> Result<F> {
    assert_eq!(size_of::<F>(), size_of::<*mut c_void>());
    // SAFETY: `library` is a live dlopen handle.
    let address = unsafe { libc::dlsym(library, name.as_ptr()) };
    if address.is_null() {
        return Err(Error::unavailable(format!(
            "libnvidia-ml has no {}",
            name.to_string_lossy()
        )));
    }
    // SAFETY: the caller vouches for the type; the sizes match.
    Ok(unsafe { std::mem::transmute_copy(&address) })
}

/// The driver takes a fan command only from a caller holding CAP_SYS_ADMIN at that moment: having
/// it when NVML started is not enough. The unit leaves the helper that one capability; it is kept
/// permitted but not effective, and raised on the calling thread for the command alone.
/// Capabilities belong to threads, so no other thread has it meanwhile, and threads started after
/// `lower` begin without it.
mod admin {
    use std::ffi::c_int;

    #[repr(C)]
    struct Header {
        version: u32,
        pid: c_int,
    }

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct Data {
        effective: u32,
        permitted: u32,
        inheritable: u32,
    }

    const LINUX_CAPABILITY_VERSION_3: u32 = 0x2008_0522;
    /// CAP_SYS_ADMIN is capability 21, in the first word.
    const SYS_ADMIN: u32 = 1 << 21;

    fn get() -> Option<[Data; 2]> {
        let mut header = Header {
            version: LINUX_CAPABILITY_VERSION_3,
            pid: 0,
        };
        let mut data = [Data::default(); 2];
        // SAFETY: a version 3 header with room for its two words.
        let code = unsafe { libc::syscall(libc::SYS_capget, &mut header, data.as_mut_ptr()) };
        (code == 0).then_some(data)
    }

    fn set_effective(on: bool) -> bool {
        let Some(mut data) = get() else {
            return false;
        };
        if data[0].permitted & SYS_ADMIN == 0 {
            return false;
        }
        if on {
            data[0].effective |= SYS_ADMIN;
        } else {
            data[0].effective &= !SYS_ADMIN;
        }
        let mut header = Header {
            version: LINUX_CAPABILITY_VERSION_3,
            pid: 0,
        };
        // SAFETY: as in `get`; this thread's own sets, effective within permitted.
        unsafe { libc::syscall(libc::SYS_capset, &mut header, data.as_ptr()) == 0 }
    }

    pub fn lower() {
        set_effective(false);
    }

    /// Without the capability permitted the command runs anyway, and the driver refuses it.
    pub fn raised<T>(command: impl FnOnce() -> T) -> T {
        let raised = set_effective(true);
        let result = command();
        if raised {
            set_effective(false);
        }
        result
    }
}
