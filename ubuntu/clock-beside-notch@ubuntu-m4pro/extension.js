import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

export default class ClockBesideNotch extends Extension {
    enable() {
        this._clock = Main.panel.statusArea.dateMenu.container;
        this._clock.get_parent()?.remove_child(this._clock);
        Main.panel._rightBox.insert_child_at_index(this._clock, 0);
    }

    disable() {
        this._clock.get_parent()?.remove_child(this._clock);
        Main.panel._centerBox.insert_child_at_index(this._clock, 0);
        this._clock = null;
    }
}
