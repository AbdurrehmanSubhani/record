import AVFoundation

extension AudioRecordingDelegate {
  func initAVAudioSession(config: RecordConfig, manageAudioSession: Bool) throws {
    let manage = manageAudioSession && config.iosConfig.manageAudioSession

    let audioSession = AVAudioSession.sharedInstance()
    
    do {
      try audioSession.setPreferredSampleRate((config.sampleRate <= 48000) ? Double(config.sampleRate) : 48000.0)
    } catch {
      throw RecorderError.error(message: "Failed to start recording", details: "setPreferredSampleRate: \(error.localizedDescription)")
    }
    
    if #available(iOS 14.5, *) {
      do {
        try audioSession.setPrefersNoInterruptionsFromSystemAlerts(config.audioInterruption == AudioInterruptionMode.none)
      } catch {
        throw RecorderError.error(message: "Failed to start recording", details: "setPrefersNoInterruptionsFromSystemAlerts: \(error.localizedDescription)")
      }
    }
    
    if manage {
      do {
        // Enhanced session configuration for streaming with proper echo cancellation
        let options = AVAudioSession.CategoryOptions(config.iosConfig.categoryOptions)
        
        if config.echoCancel {
          // Use voice chat mode for proper acoustic echo cancellation
          // This prevents speaker audio from being picked up by microphone
          try audioSession.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: options
          )
        } else {
          // Standard configuration for non-echo-cancel scenarios
          try audioSession.setCategory(
            .playAndRecord,
            options: options
          )
        }
      } catch {
        throw RecorderError.error(message: "Failed to start recording", details: "setCategory: \(error.localizedDescription)")
      }

      do {
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation) // Must be done before setting channels and others
      } catch {
        throw RecorderError.error(message: "Failed to start recording", details: "setActive: \(error.localizedDescription)")
      }
      
      // Optimize for streaming scenarios with echo cancellation
      if config.echoCancel {
        do {
          // Set preferred sample rate for consistent audio processing
          try audioSession.setPreferredSampleRate(Double(config.sampleRate))
          // Optimize buffer duration for real-time processing
          try audioSession.setPreferredIOBufferDuration(0.01) // 10ms
        } catch {
          // Non-fatal: continue if these optimizations fail
          print("Warning: Failed to apply streaming optimizations: \(error)")
        }
      }
    }
    
    do {
      let newPreferredInputNumberOfChannels = min(config.numChannels, audioSession.maximumInputNumberOfChannels)

      if newPreferredInputNumberOfChannels > 0 {
        try audioSession.setPreferredInputNumberOfChannels(newPreferredInputNumberOfChannels)
      }
    } catch {
      throw RecorderError.error(message: "Failed to start recording", details: "setPreferredInputNumberOfChannels: \(error.localizedDescription)")
    }
    
    do {
      try setInput(config)
    } catch {
      throw RecorderError.error(message: "Failed to start recording", details: "setInput: \(error.localizedDescription)")
    }
    
    NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: nil,
      queue: nil,
      using: onAudioSessionInterruption)
  }

  private func onAudioSessionInterruption(notification: Notification) -> Void {
    guard let userInfo = notification.userInfo,
          let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
      return
    }
    
    guard let config = self.config else {
      return
    }
  
    if type == AVAudioSession.InterruptionType.began {
      if config.audioInterruption != AudioInterruptionMode.none {
        pause()
      }
    } else if type == AVAudioSession.InterruptionType.ended {
      if config.audioInterruption == AudioInterruptionMode.pauseResume {
        guard let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt else {
          return
        }
        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)

        if options.contains(.shouldResume) {
          do { try resume() } catch {}
        } else {
          stop { path in }
        }
      }
    }
  }

  private func setInput(_ config: RecordConfig) throws {
    guard let device = config.device else {
      return
    }
    
    let inputs = try listInputDevices()
    guard let inputs = inputs else {
      return
    }
    
    let audioSession = AVAudioSession.sharedInstance()
    
    for input in inputs {
      if input.uid == device.id {
        try audioSession.setPreferredInput(input)
        break
      }
    }
  }
}
