use crate::api::window::WindowSignal;
use std::cell::Cell;

#[derive(Default)]
pub(super) struct Visibility {
    locked: Cell<bool>,
    off: Cell<bool>,
}

impl Visibility {
    pub const fn new() -> Self {
        Self {
            locked: Cell::new(false),
            off: Cell::new(false),
        }
    }

    pub fn lock(&self, locked: bool) -> Option<WindowSignal> {
        self.change(&self.locked, locked)
    }

    pub fn display(&self, status: u8) -> Option<WindowSignal> {
        self.change(&self.off, status == 0)
    }

    fn change(&self, reason: &Cell<bool>, value: bool) -> Option<WindowSignal> {
        let unseen = self.locked.get() || self.off.get();
        reason.set(value);
        match (unseen, self.locked.get() || self.off.get()) {
            (false, true) => Some(WindowSignal::ScreensUnseen),
            (true, false) => Some(WindowSignal::ScreensSeen),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wake_and_unlock_must_both_arrive_in_either_order() {
        let view = Visibility::new();
        assert_eq!(view.display(2), None);
        assert_eq!(view.lock(true), Some(WindowSignal::ScreensUnseen));
        assert_eq!(view.display(0), None);
        assert_eq!(view.lock(false), None);
        assert_eq!(view.display(2), Some(WindowSignal::ScreensSeen));
        assert_eq!(view.display(0), Some(WindowSignal::ScreensUnseen));
        assert_eq!(view.lock(true), None);
        assert_eq!(view.display(1), None);
        assert_eq!(view.lock(false), Some(WindowSignal::ScreensSeen));
        assert_eq!(view.lock(false), None);
    }
}
