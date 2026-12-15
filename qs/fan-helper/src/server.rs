use std::{
    collections::BTreeSet,
    io::{BufRead, BufReader, Read, Write},
    os::unix::net::{UnixListener, UnixStream},
    sync::{Arc, Mutex, MutexGuard},
    thread,
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};

use crate::{
    controller::Controller,
    error::{Error, Result},
};

const MAX_REQUEST_BYTES: u64 = 4096;
const MAX_CLIENTS: usize = 8;
const WATCHDOG_TICK: Duration = Duration::from_millis(200);

#[derive(Debug, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase", deny_unknown_fields)]
enum Request {
    Status,
    Set { fan: String, percent: u8 },
    Auto { fan: String },
    Release,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct Response {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
    available: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    reason: Option<String>,
    lease_seconds: u32,
    renewal_seconds: u32,
    holding: bool,
    busy: bool,
    fans: Vec<FanStatus>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct FanStatus {
    id: String,
    label: String,
    kind: &'static str,
    mode: &'static str,
    percent: u8,
    minimum_percent: u8,
    /// -1 when nothing measures the fan's speed.
    rpm: i64,
}

struct Holder {
    client: u64,
    expires_at: Instant,
}

#[derive(Default)]
struct State {
    holder: Option<Holder>,
    manual: BTreeSet<String>,
    clients: usize,
    next_client: u64,
}

pub struct Helper {
    controller: Controller,
    lease: Duration,
    state: Mutex<State>,
}

impl Helper {
    pub fn new(controller: Controller) -> Self {
        let lease = Duration::from_secs(u64::from(controller.policy().lease_seconds));
        Self {
            controller,
            lease,
            state: Mutex::new(State::default()),
        }
    }

    pub fn controller(&self) -> &Controller {
        &self.controller
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        self.state
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    pub fn force_auto(&self, reason: &str) {
        let mut state = self.lock();
        self.force_auto_locked(&mut state, reason);
    }

    fn force_auto_locked(&self, state: &mut State, reason: &str) {
        if state.holder.is_some() || !state.manual.is_empty() {
            eprintln!("returning every fan to firmware control: {reason}");
        }
        state.holder = None;
        state.manual.clear();
        self.controller.restore_all_best_effort();
    }

    fn connect(&self) -> Option<u64> {
        let mut state = self.lock();
        if state.clients >= MAX_CLIENTS {
            return None;
        }
        state.clients += 1;
        state.next_client += 1;
        Some(state.next_client)
    }

    fn disconnect(&self, client: u64) {
        let mut state = self.lock();
        state.clients -= 1;
        if state
            .holder
            .as_ref()
            .is_some_and(|holder| holder.client == client)
        {
            self.force_auto_locked(&mut state, "controlling client disconnected");
        }
    }

    fn watchdog_tick(&self) {
        let mut state = self.lock();
        let Some(holder) = &state.holder else {
            return;
        };
        if Instant::now() >= holder.expires_at {
            self.force_auto_locked(&mut state, "lease expired");
        } else if let Err(error) = self.controller.ensure_thermally_safe() {
            self.force_auto_locked(&mut state, &error.to_string());
        }
    }

    fn handle(&self, client: u64, line: &str) -> String {
        let mut state = self.lock();
        let holds = |state: &State| {
            state
                .holder
                .as_ref()
                .is_some_and(|holder| holder.client == client)
        };
        if holds(&state) {
            state.holder = Some(Holder {
                client,
                expires_at: Instant::now() + self.lease,
            });
        }

        let result = serde_json::from_str::<Request>(line)
            .map_err(Error::from)
            .and_then(|request| self.apply(&mut state, client, request));

        let error = result.err().map(|error| error.to_string());
        let status = self.controller.status();
        let policy = self.controller.policy();
        let response = Response {
            ok: error.is_none(),
            error,
            available: !status.fans.is_empty(),
            reason: status.problem.as_ref().map(ToString::to_string),
            lease_seconds: policy.lease_seconds,
            renewal_seconds: policy.renewal_seconds,
            holding: holds(&state),
            busy: state.holder.is_some() && !holds(&state),
            fans: status
                .fans
                .into_iter()
                .map(|fan| FanStatus {
                    id: fan.id,
                    label: fan.label,
                    kind: fan.kind.as_str(),
                    mode: fan.mode.as_str(),
                    percent: fan.percent,
                    minimum_percent: fan.minimum_percent,
                    rpm: fan.rpm.map_or(-1, i64::from),
                })
                .collect(),
        };
        serde_json::to_string(&response).expect("response serializes")
    }

    fn apply(&self, state: &mut State, client: u64, request: Request) -> Result<()> {
        let other_holder = state
            .holder
            .as_ref()
            .is_some_and(|holder| holder.client != client);
        match request {
            Request::Status => Ok(()),
            Request::Set { fan, percent } => {
                if other_holder {
                    return Err(Error::lease("another client is controlling the fans"));
                }
                if let Err(error) = self.controller.set_percent(&fan, percent) {
                    self.force_auto_locked(state, &error.to_string());
                    return Err(error);
                }
                state.manual.insert(fan);
                state.holder = Some(Holder {
                    client,
                    expires_at: Instant::now() + self.lease,
                });
                Ok(())
            }
            Request::Auto { fan } => {
                if other_holder {
                    return Err(Error::lease("another client is controlling the fans"));
                }
                self.controller.restore_fan(&fan)?;
                state.manual.remove(&fan);
                if state.manual.is_empty() {
                    state.holder = None;
                }
                Ok(())
            }
            Request::Release => {
                if !other_holder {
                    self.force_auto_locked(state, "client released control");
                }
                Ok(())
            }
        }
    }
}

pub fn spawn_watchdog(helper: Arc<Helper>) {
    thread::spawn(move || {
        loop {
            thread::sleep(WATCHDOG_TICK);
            helper.watchdog_tick();
        }
    });
}

pub fn serve(helper: Arc<Helper>, listener: UnixListener) -> Result<()> {
    for stream in listener.incoming() {
        let stream = match stream {
            Ok(stream) => stream,
            Err(error) => {
                eprintln!("error: failed to accept a client: {error}");
                continue;
            }
        };
        let Some(client) = helper.connect() else {
            continue;
        };
        let helper = Arc::clone(&helper);
        thread::spawn(move || {
            if let Err(error) = serve_client(&helper, client, stream) {
                eprintln!("client {client} ended with an error: {error}");
            }
            helper.disconnect(client);
        });
    }
    Ok(())
}

fn serve_client(helper: &Helper, client: u64, stream: UnixStream) -> Result<()> {
    let mut writer = stream.try_clone()?;
    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    loop {
        line.clear();
        let read = (&mut reader).take(MAX_REQUEST_BYTES).read_line(&mut line)?;
        if read == 0 {
            return Ok(());
        }
        if !line.ends_with('\n') {
            return Err(Error::request("request exceeds 4 KiB or is unterminated"));
        }
        let request = line.trim();
        if request.is_empty() {
            continue;
        }
        let response = helper.handle(client, request);
        writer.write_all(response.as_bytes())?;
        writer.write_all(b"\n")?;
    }
}

#[cfg(test)]
mod tests {
    use std::{thread, time::Duration};

    use serde_json::Value;

    use super::Helper;
    use crate::{controller::Controller, gpu::tests::FakeGpu, sysfs::tests::FakeHwmon};

    fn call(helper: &Helper, client: u64, request: &str) -> Value {
        serde_json::from_str(&helper.handle(client, request)).unwrap()
    }

    fn helper(hw: &FakeHwmon) -> Helper {
        connected(Helper::new(hw.controller()))
    }

    /// The board fan from `hw` and one GPU fan.
    fn with_gpu(hw: &FakeHwmon, gpu: &FakeGpu) -> Helper {
        connected(Helper::new(Controller::new(hw.hwmon(), Some(gpu.fans()))))
    }

    fn connected(helper: Helper) -> Helper {
        helper.connect();
        helper.connect();
        helper
    }

    #[test]
    fn status_reports_fans_without_taking_the_lease() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        let status = call(&helper, 1, r#"{"op":"status"}"#);
        assert_eq!(status["ok"], true);
        assert_eq!(status["available"], true);
        assert_eq!(status["holding"], false);
        assert_eq!(status["fans"][0]["id"], "nct6797:pwm1");
        assert_eq!(status["fans"][0]["mode"], "auto");
        assert_eq!(status["fans"][0]["minimumPercent"], 30);
    }

    #[test]
    fn set_takes_the_lease_and_excludes_other_clients() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        let set = call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        assert_eq!(set["holding"], true);
        assert_eq!(set["fans"][0]["mode"], "manual");

        let other = call(
            &helper,
            2,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":40}"#,
        );
        assert_eq!(other["ok"], false);
        assert_eq!(other["busy"], true);
        assert_eq!(other["fans"][0]["percent"], 70);
    }

    #[test]
    fn disconnect_restores_auto() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        helper.disconnect(1);
        assert_eq!(hw.read("pwm1_enable"), "5");
        assert_eq!(call(&helper, 2, r#"{"op":"status"}"#)["busy"], false);
    }

    #[test]
    fn auto_on_last_manual_fan_drops_the_lease() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        let auto = call(&helper, 1, r#"{"op":"auto","fan":"nct6797:pwm1"}"#);
        assert_eq!(auto["holding"], false);
        assert_eq!(hw.read("pwm1_enable"), "5");
    }

    #[test]
    fn lease_expiry_restores_auto() {
        let hw = FakeHwmon::new();
        let mut helper = helper(&hw);
        helper.lease = Duration::from_millis(50);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        thread::sleep(Duration::from_millis(80));
        helper.watchdog_tick();
        assert_eq!(hw.read("pwm1_enable"), "5");
    }

    #[test]
    fn critical_temperature_revokes_the_lease() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        hw.set_temperature(95_000);
        helper.watchdog_tick();
        assert_eq!(hw.read("pwm1_enable"), "5");
        assert_eq!(call(&helper, 1, r#"{"op":"status"}"#)["holding"], false);
    }

    #[test]
    fn malformed_requests_are_rejected_without_side_effects() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        let reply = call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":300}"#,
        );
        assert_eq!(reply["ok"], false);
        assert_eq!(hw.read("pwm1_enable"), "5");
    }

    #[test]
    fn rejected_set_from_the_holder_restores_auto() {
        let hw = FakeHwmon::new();
        let helper = helper(&hw);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        let reply = call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":150}"#,
        );
        assert_eq!(reply["ok"], false);
        assert_eq!(reply["holding"], false);
        assert_eq!(hw.read("pwm1_enable"), "5");
    }

    const SET_GPU_45: &str = r#"{"op":"set","fan":"nvidia0:fan0","percent":45}"#;

    #[test]
    fn gpu_fans_follow_the_board_fans() {
        let hw = FakeHwmon::new();
        let gpu = FakeGpu::new(1);
        let status = call(&with_gpu(&hw, &gpu), 1, r#"{"op":"status"}"#);
        assert_eq!(status["fans"][0]["kind"], "board");
        assert_eq!(status["fans"][1]["id"], "nvidia0:fan0");
        assert_eq!(status["fans"][1]["label"], "GPU");
        assert_eq!(status["fans"][1]["kind"], "gpu");
        assert_eq!(status["fans"][1]["mode"], "auto");
        assert_eq!(status["fans"][1]["minimumPercent"], 27);
        assert_eq!(status["fans"][1]["rpm"], 1320);
    }

    #[test]
    fn a_gpu_fan_set_takes_the_lease_and_disconnect_returns_it_to_the_driver() {
        let hw = FakeHwmon::new();
        let gpu = FakeGpu::new(1);
        let helper = with_gpu(&hw, &gpu);
        let set = call(&helper, 1, SET_GPU_45);
        assert_eq!(set["holding"], true);
        assert_eq!(set["fans"][1]["mode"], "manual");
        assert_eq!(set["fans"][1]["percent"], 45);
        let other = call(&helper, 2, r#"{"op":"auto","fan":"nvidia0:fan0"}"#);
        assert_eq!(other["busy"], true);
        assert!(gpu.fan(0).manual);
        helper.disconnect(1);
        assert!(!gpu.fan(0).manual);
    }

    #[test]
    fn a_gpu_fan_returns_to_auto_when_the_lease_expires() {
        let hw = FakeHwmon::new();
        let gpu = FakeGpu::new(1);
        let mut helper = with_gpu(&hw, &gpu);
        helper.lease = Duration::from_millis(50);
        call(&helper, 1, SET_GPU_45);
        thread::sleep(Duration::from_millis(80));
        helper.watchdog_tick();
        assert!(!gpu.fan(0).manual);
    }

    #[test]
    fn a_hot_gpu_returns_every_fan_to_auto() {
        let hw = FakeHwmon::new();
        let gpu = FakeGpu::new(1);
        let helper = with_gpu(&hw, &gpu);
        call(
            &helper,
            1,
            r#"{"op":"set","fan":"nct6797:pwm1","percent":70}"#,
        );
        call(&helper, 1, SET_GPU_45);
        // The policy's 90 °C comes before this GPU's 96 °C slowdown.
        gpu.state().temperature = 90;
        helper.watchdog_tick();
        assert_eq!(hw.read("pwm1_enable"), "5");
        assert!(!gpu.fan(0).manual);
        let refused = call(&helper, 1, SET_GPU_45);
        assert_eq!(refused["ok"], false);
        assert!(!gpu.fan(0).manual);
    }

    #[test]
    fn a_hot_cpu_refuses_a_gpu_fan() {
        let hw = FakeHwmon::new();
        let gpu = FakeGpu::new(1);
        let helper = with_gpu(&hw, &gpu);
        hw.set_temperature(91_000);
        let refused = call(&helper, 1, SET_GPU_45);
        assert_eq!(refused["ok"], false);
        assert!(!gpu.fan(0).manual);
    }

    #[test]
    fn the_gpu_works_where_hwmon_has_nothing_to_offer() {
        let hw = FakeHwmon::new();
        // No guard sensor, so hwmon discovery offers nothing.
        std::fs::write(hw.sensor.join("name"), "acpitz").unwrap();
        let gpu = FakeGpu::new(1);
        let helper = connected(Helper::new(Controller::new(
            hw.discovering(),
            Some(gpu.fans()),
        )));
        let set = call(&helper, 1, SET_GPU_45);
        assert_eq!(set["ok"], true);
        assert_eq!(set["available"], true);
        assert_eq!(set["fans"].as_array().unwrap().len(), 1);
        assert!(set["reason"].is_string());
        helper.force_auto("test");
        assert!(!gpu.fan(0).manual);
    }
}
