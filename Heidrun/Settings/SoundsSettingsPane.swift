import HeidrunUI
import SwiftUI

struct SoundsSettingsPane: View {
    @AppStorage(SoundPlayer.enabledDefaultsKey) private var soundsEnabled: Bool = true

    var body: some View {
        Form {
            SettingsPaneHeader(pane: .sounds)
            Section {
                Toggle(isOn: $soundsEnabled) {
                    SettingsRowLabel("Play sound effects", symbol: "speaker.wave.2")
                }
            }
            Section("Sounds") {
                ForEach(SoundCue.allCases, id: \.self) { cue in
                    SoundCueRow(cue: cue)
                }
            }
            .disabled(!soundsEnabled)
        }
    }
}
