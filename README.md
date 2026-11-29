 Audio + Video Denoising — DSP Project

  What it does

  This project takes a real video clip with sound and shows how Digital Signal Processing removes noise from both the picture and the audio. We add noise on
  purpose, then remove it, and measure how much better it got.

  Why add noise manually?

  To prove the filter works, we need a clean reference to compare against. So the pipeline is: clean → add noise → remove noise → measure improvement. If we
  just used an already-noisy clip, we couldn't prove anything with numbers.

  The video part (color)

  1. Read the frames and shrink them a bit (for speed).
  2. Add two kinds of noise: salt & pepper (random black/white dots) and Gaussian (grainy fuzz).
  3. Clean it in two steps:
    - Median filter — removes the salt & pepper by replacing each pixel with the middle value of its neighbours (throws out the broken dots).
    - Bilateral filter — removes the grain but keeps edges sharp (it ignores neighbours that are very different in brightness, so it doesn't blur across
  borders).
  4. Measure quality with PSNR (higher = closer to the original).
    - Result: noisy ≈ 16 dB → cleaned ≈ 32 dB. Big improvement.

  The audio part

  1. Read the soundtrack from the video.
  2. Add mains hum — a tonal buzz (pure tones at fixed frequencies, like the hum you get from electrical wiring).
  3. Clean it with notch filters — each one cuts out exactly one hum frequency and leaves the music untouched.
  4. Measure quality with SNR (higher = cleaner).
    - Result: noisy ≈ 2 dB → cleaned ≈ 17 dB. The buzz is gone, music stays.

  The key lesson

  The right filter depends on the type of noise.
  - Random dots → median filter.
  - Grain, keep edges → bilateral filter.
  - Tonal buzz → notch filter.
  - Broadband (white) noise is the hardest — it overlaps the signal at every frequency, so no filter removes it cleanly. There is no single universal
  filter.

  How to run

  1. Put the video file in the same folder.
  2. Open av_denoise.m in MATLAB and press Run.
  3. You will see the video (noisy vs cleaned) and hear the audio (noisy buzz, then cleaned) played in sync.

  Requirements

  Base MATLAB only. No extra toolboxes needed — all filters (median, bilateral, notch, FFT spectrogram) are written from scratch.
