use super::super::{emit, visibility::Visibility};
use std::cell::Cell;
use windows_sys::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows_sys::Win32::System::Power::{
    RegisterPowerSettingNotification, UnregisterPowerSettingNotification, HPOWERNOTIFY,
    POWERBROADCAST_SETTING,
};
use windows_sys::Win32::System::RemoteDesktop::{
    WTSRegisterSessionNotification, WTSUnRegisterSessionNotification, NOTIFY_FOR_THIS_SESSION,
};
use windows_sys::Win32::System::SystemServices::GUID_SESSION_DISPLAY_STATUS;
use windows_sys::Win32::UI::WindowsAndMessaging::{
    DEVICE_NOTIFY_WINDOW_HANDLE, PBT_APMRESUMEAUTOMATIC, PBT_APMRESUMESUSPEND,
    PBT_POWERSETTINGCHANGE, WM_POWERBROADCAST, WM_WTSSESSION_CHANGE, WTS_SESSION_LOCK,
    WTS_SESSION_UNLOCK,
};

pub(super) struct Monitor {
    power: Cell<HPOWERNOTIFY>,
    session: Cell<bool>,
    visibility: Visibility,
}

impl Monitor {
    pub const fn new() -> Self {
        Self {
            power: Cell::new(0),
            session: Cell::new(false),
            visibility: Visibility::new(),
        }
    }

    pub fn start(&self, hwnd: HWND) {
        unsafe {
            self.session
                .set(WTSRegisterSessionNotification(hwnd, NOTIFY_FOR_THIS_SESSION) != 0);
            self.power.set(RegisterPowerSettingNotification(
                hwnd,
                &GUID_SESSION_DISPLAY_STATUS,
                DEVICE_NOTIFY_WINDOW_HANDLE,
            ));
        }
    }

    pub fn stop(&self, hwnd: HWND) {
        unsafe {
            if self.session.replace(false) {
                WTSUnRegisterSessionNotification(hwnd);
            }
            let handle = self.power.replace(0);
            if handle != 0 {
                UnregisterPowerSettingNotification(handle);
            }
        }
    }

    pub unsafe fn handle(&self, message: u32, wparam: WPARAM, lparam: LPARAM) {
        let signal = match (message, wparam as u32) {
            (WM_WTSSESSION_CHANGE, WTS_SESSION_LOCK) => self.visibility.lock(true),
            (WM_WTSSESSION_CHANGE, WTS_SESSION_UNLOCK) => self.visibility.lock(false),
            (WM_POWERBROADCAST, PBT_APMRESUMEAUTOMATIC | PBT_APMRESUMESUSPEND) => {
                crate::network::resumed();
                return;
            }
            (WM_POWERBROADCAST, PBT_POWERSETTINGCHANGE) if lparam != 0 => {
                let setting = &*(lparam as *const POWERBROADCAST_SETTING);
                let id = setting.PowerSetting;
                let guid = GUID_SESSION_DISPLAY_STATUS;
                if setting.DataLength != 4
                    || id.data1 != guid.data1
                    || id.data2 != guid.data2
                    || id.data3 != guid.data3
                    || id.data4 != guid.data4
                {
                    return;
                }
                self.visibility.display(setting.Data[0])
            }
            _ => return,
        };
        if let Some(signal) = signal {
            emit(signal);
        }
    }
}
