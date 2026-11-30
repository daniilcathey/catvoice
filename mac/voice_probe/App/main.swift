// Приложение-контейнер: при запуске сообщает системе, что набор голосов изменился, и выходит.
import AVFoundation
import Foundation

AVSpeechSynthesisProviderVoice.updateSpeechVoices()
print("CatVoiceProbe: updateSpeechVoices() вызван")
RunLoop.main.run(until: Date().addingTimeInterval(3))
