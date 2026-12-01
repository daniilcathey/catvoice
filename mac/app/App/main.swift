// CatVoice.app — контейнер голосового расширения. При запуске сообщает системе, что набор голосов изменился, и выходит.
// Запускает его установщик (mac/install.sh); окна и значка в Dock нет.
import AVFoundation
import Foundation

AVSpeechSynthesisProviderVoice.updateSpeechVoices()
print("CatVoice: updateSpeechVoices() вызван")
RunLoop.main.run(until: Date().addingTimeInterval(3))
