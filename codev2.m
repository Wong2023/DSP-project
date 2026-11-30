clear; clc; close all;

% ---------- Parameters ----------
mediaFile  = 'clip2.mp4';   % video file (renamed from the emoji name)
maxFrames  = 60;            % video frames to process (60 at 30 fps = 2 s)
targetW    = 960;           % downscaled width (quality of video)
vSigma     = 0.10;          % video Gaussian noise strength
vSaltPep   = 0.05;          % video salt & pepper fraction
% Hum frequencies chosen in the AUDIBLE range for laptop speakers.
% Real mains hum is 50/100 Hz, but laptop speakers barely play below ~200 Hz,
% so we use higher harmonics (200..1000 Hz) that you can actually hear.
humFreqs   = [200 400 600 800 1000];  % tonal hum harmonics (Hz)
humAmp     = 0.60;          % hum loudness relative to the signal (louder = more audible)
slowFactor = 2.0;           % playback slow-down (1 = real speed, 2 = half speed)
rng(1);                     % reproducible noise


%% =================================================================
%  PART 1 — VIDEO
%% =================================================================
fprintf('==================== VIDEO ====================\n');

if ~isfile(mediaFile)
    error('File "%s" not found in the project folder.', mediaFile);
end

try
    vr = VideoReader(mediaFile);
catch ME
    error('Could not open video. Codec may be unsupported. MATLAB: %s', ME.message);
end
fprintf('Video opened: %dx%d, %.1f fps\n', vr.Width, vr.Height, vr.FrameRate);

% Read and downscale color frames into a 4-D array H x W x 3 x N
scale = targetW / vr.Width;
clean = [];
cnt = 0;
while hasFrame(vr) && cnt < maxFrames
    frame = double(readFrame(vr)) / 255;
    cnt = cnt + 1;
    clean(:,:,:,cnt) = imresize_rgb(frame, scale);  %#ok<AGROW>
end
[H, W, ~, nFrames] = size(clean);
fprintf('Took %d color frames, frame size %dx%d\n', nFrames, H, W);

% Add noise, then denoise (per R,G,B channel)
vNoisy = add_video_noise(clean, vSigma, vSaltPep);
fprintf('Filtering video (median + edge-preserving bilateral)...\n');
vMedian = apply_rgb(@(x) spatial_median(x, 3), vNoisy);
vClean  = apply_rgb(@(x) bilateral_filter(x, 2, 2.0, 0.15), vMedian);

fprintf('Video PSNR (dB, higher = better):\n');
fprintf('   noisy:              %.2f\n', psnr_video(vNoisy, clean));
fprintf('   median + bilateral: %.2f\n', psnr_video(vClean, clean));


%% =================================================================
%  PART 2 — AUDIO
%% =================================================================
fprintf('\n==================== AUDIO ====================\n');

try
    [aClean, afs] = audioread(mediaFile);   % waveform + sample rate
catch ME
    warning(['Could not read audio from the file. On Windows audioread\n' ...
             'needs a system codec for AAC. Skipping audio part.\n' ...
             'MATLAB: %s'], ME.message);
    aClean = [];
end

if ~isempty(aClean)
    % Take exactly the audio segment matching the video duration
    dur = nFrames / vr.FrameRate;           % video length in seconds
    nS  = min(size(aClean,1), round(dur * afs));
    aClean = aClean(1:nS, :);
    if size(aClean,2) > 1, aClean = mean(aClean,2); end   % stereo -> mono
    fprintf('Audio read: %.2f s, %d Hz\n', nS/afs, afs);

    % Add mains hum (tonal noise: 50 Hz + harmonics)
    aNoisy = add_hum(aClean, afs, humFreqs, humAmp);

    % Denoise with notch filters tuned to the hum frequencies
    fprintf('Denoising audio (notch filters at %s Hz)...\n', mat2str(humFreqs));
    aDen = aNoisy;
    for hf = humFreqs
        aDen = notch_filter(aDen, afs, hf, 4);   % Q-ish bandwidth 4 Hz
    end

    fprintf('Audio SNR (dB, higher = better):\n');
    fprintf('   noisy (with hum):     %.2f\n', snr_audio(aNoisy, aClean));
    fprintf('   notch-filtered:       %.2f\n', snr_audio(aDen,   aClean));

    % Spectrograms for the report — the hum shows as bright horizontal
    % lines at 50/100/150/200 Hz in "noisy" that disappear after notching.
    figure('Name','Audio: noisy vs denoised (spectrogram)');
    subplot(2,1,1); simple_spectrogram(aNoisy, afs); title('Noisy audio (hum = horizontal lines)'); ylim([0 0.5]);
    subplot(2,1,2); simple_spectrogram(aDen,   afs); title('Notch-filtered audio (lines removed)'); ylim([0 0.5]);
end


%% =================================================================
%  PART 3 — SHOW VIDEO + PLAY AUDIO
%% =================================================================
% Single-frame video comparison
k = round(nFrames/2);
figure('Name','Video: method comparison (single frame)');
subplot(1,3,1); image(clean(:,:,:,k));  title('Original'); axis image off;
subplot(1,3,2); image(vNoisy(:,:,:,k)); title('Noisy');    axis image off;
subplot(1,3,3); image(vClean(:,:,:,k)); title('Denoised'); axis image off;

% Play video AND audio together, SYNCHRONIZED to a real clock.
% Problem with pause(1/fps): drawing a 960px color frame takes longer than
% 1/30 s, so the video lags while the audio plays in real time -> audio
% finishes early. Fix: pick the frame by ELAPSED wall-clock time (tic/toc).
% If the computer is slow it drops frames, but audio and video stay in step.
hasAudio = exist('aNoisy','var') && ~isempty(aNoisy);
fps = vr.FrameRate;

% Pass 1: NOISY video + NOISY audio, clock-synchronized
fprintf('\nPlaying NOISY video + audio together (%.1fx speed)...\n', 1/slowFactor);
figure('Name','Noisy (video + audio)');
play_synced(vNoisy, aNoisy, afs, fps, hasAudio, slowFactor, 'NOISY (video + sound)');
pause(0.4);

% Pass 2: DENOISED video + DENOISED audio, clock-synchronized
fprintf('Playing DENOISED video + audio together (%.1fx speed)...\n', 1/slowFactor);
figure('Name','Denoised (video + audio)');
play_synced(vClean, aDen, afs, fps, hasAudio, slowFactor, 'DENOISED (video + sound)');
fprintf('Done.\n');


%% =================== CONCLUSIONS (console) ===================
fprintf('\n===================== CONCLUSIONS =====================\n');
fprintf('VIDEO: median removes salt&pepper (discards outlier pixels),\n');
fprintf('   bilateral removes Gaussian noise while preserving edges\n');
fprintf('   -> highest PSNR, clean AND sharp.\n');
fprintf('AUDIO: mains hum is TONAL noise (energy on a few narrow lines:\n');
fprintf('   50 Hz + harmonics). Notch filters cut exactly those lines and\n');
fprintf('   leave the music, so the hum is removed cleanly -> higher SNR.\n');
fprintf('KEY LESSON: the right filter depends on the noise TYPE.\n');
fprintf('   Narrow (tonal) noise -> notch filter works perfectly.\n');
fprintf('   Broadband (white) noise overlaps the signal everywhere and is\n');
fprintf('   far harder to remove -> no single filter is universal.\n');
fprintf('=======================================================\n');




%% =================================================================
%  SAVING VIDEOS (NOISY AND DENOISED)
%% =================================================================
noisyOutFile = save_video_clip(vNoisy, fps / slowFactor, 'out_noisy_clip.mp4');
cleanOutFile = save_video_clip(vClean, fps / slowFactor, 'out_denoised_clip.mp4');

% 1. Saving video no audio
save_video_clip(vNoisy, fps / slowFactor, noisyOutFile);

% 2. Saving denoised video no audio
save_video_clip(vClean, fps / slowFactor, cleanOutFile);

% 3. If audio exists save them to wav. files
if hasAudio
    audiowrite('out_noisy_audio.wav',   normalize_audio(aNoisy), round(afs / slowFactor));
    audiowrite('out_denoised_audio.wav', normalize_audio(aDen),   round(afs / slowFactor));
end

fprintf('Файлы сохранены: "%s" и "%s"\n', noisyOutFile, cleanOutFile);


%% ======================= PLAYBACK =======================

% Play a color video (H x W x 3 x N) with audio, synced to a real clock.
% The displayed frame is chosen by elapsed time, so total playback time
% equals the audio length regardless of how fast frames draw.
% slowFactor > 1 slows everything down: the video is stretched in time and
% the audio is played at a lower sample rate (afs/slowFactor) so both end
% together (the sound also drops in pitch, like a vinyl played slower).
function play_synced(vid, audio, afs, fps, hasAudio, slowFactor, titleStr)
    nFrames  = size(vid, 4);
    duration = (nFrames / fps) * slowFactor;        % slowed video length (s)
    hImg = image(vid(:,:,:,1)); axis image off; title(titleStr);

    if hasAudio, soundsc(audio, afs / slowFactor); end   % slower playback
    t0 = tic;                                       % start clock with the sound
    while true
        elapsed = toc(t0);
        if elapsed >= duration, break; end
        f = min(nFrames, floor(elapsed/slowFactor * fps) + 1);  % frame for "now"
        set(hImg, 'CData', vid(:,:,:,f));           % update image in place
        drawnow;
    end
    set(hImg, 'CData', vid(:,:,:,nFrames)); drawnow;  % land on last frame
end


%% ======================= VIDEO FUNCTIONS =======================

function out = apply_rgb(filterFn, v)
    out = zeros(size(v));
    for c = 1:3
        channel = squeeze(v(:,:,c,:));
        if ndims(channel) == 2
            channel = reshape(channel, size(v,1), size(v,2), 1);
        end
        out(:,:,c,:) = filterFn(channel);
    end
end

function out = imresize_rgb(img, scale)
    [H, W, ~] = size(img);
    newH = max(1, round(H*scale));
    newW = max(1, round(W*scale));
    step = max(1, round(1/scale));
    rIdx = round(linspace(1, H, newH));
    cIdx = round(linspace(1, W, newW));
    out = zeros(newH, newW, 3);
    for c = 1:3
        ch = img(:,:,c);
        if step > 1
            kernel = ones(step, step) / (step*step);
            ch = conv2(ch, kernel, 'same');
        end
        out(:,:,c) = ch(rIdx, cIdx);
    end
end

function out = add_video_noise(v, sigma, spRatio)
    out = v + sigma * randn(size(v));
    mask = rand(size(v));
    out(mask < spRatio/2) = 0;
    out(mask > 1 - spRatio/2) = 1;
    out = min(max(out, 0), 1);
end

function out = spatial_median(v, k)
    pad = floor(k/2);
    [H, W, N] = size(v);
    out = zeros(H, W, N);
    for f = 1:N
        imgP = pad_replicate(v(:,:,f), pad);
        stack = zeros(H, W, k*k);
        idx = 1;
        for di = 0:k-1
            for dj = 0:k-1
                stack(:,:,idx) = imgP(1+di:H+di, 1+dj:W+dj);
                idx = idx + 1;
            end
        end
        out(:,:,f) = median(stack, 3);
    end
end

function out = bilateral_filter(v, rad, sigmaS, sigmaR)
    [H, W, N] = size(v);
    out = zeros(H, W, N);
    for f = 1:N
        img  = v(:,:,f);
        imgP = pad_replicate(img, rad);
        accum = zeros(H, W);
        wsum  = zeros(H, W);
        for di = -rad:rad
            for dj = -rad:rad
                shifted = imgP(1+rad+di:H+rad+di, 1+rad+dj:W+rad+dj);
                ws = exp(-(di^2 + dj^2) / (2*sigmaS^2));
                wr = exp(-(shifted - img).^2 / (2*sigmaR^2));
                w  = ws * wr;
                accum = accum + shifted .* w;
                wsum  = wsum + w;
            end
        end
        out(:,:,f) = accum ./ wsum;
    end
end

function imgP = pad_replicate(img, pad)
    imgP = img([ones(1,pad), 1:end, end*ones(1,pad)], ...
               [ones(1,pad), 1:end, end*ones(1,pad)]);
end

function p = psnr_video(test, ref)
    mse = mean((test(:) - ref(:)).^2);
    if mse == 0, p = Inf; else, p = 10 * log10(1 / mse); end
end


%% ======================= AUDIO FUNCTIONS =======================

% Add mains hum: sum of sine waves at the given frequencies (50 Hz + harmonics).
% This is TONAL noise — energy sits on a few narrow frequencies, unlike white
% noise which is spread everywhere. That is exactly why a notch can remove it.
function y = add_hum(x, fs, freqs, amp)
    x = x(:);
    t = (0:length(x)-1)' / fs;
    hum = zeros(size(x));
    for f = freqs
        hum = hum + sin(2*pi*f*t);
    end
    hum = hum / numel(freqs);           % normalize so amp controls loudness
    y = x + amp * hum;
end

% Notch filter — removes ONE narrow frequency, leaves everything else.
% A second-order IIR notch built from its poles and zeros (no toolboxes):
%   - zeros ON the unit circle at +/- f0  -> gain is exactly 0 at f0
%   - poles just inside the circle at radius r -> notch is narrow, the rest
%     of the spectrum passes through almost untouched.
% This is why tonal hum vanishes while the music stays: the hum lives at f0,
% the music is spread across all other frequencies.
%   f0  - frequency to kill (Hz)
%   bw  - notch width (Hz); smaller = narrower = gentler on nearby music
function y = notch_filter(x, fs, f0, bw)
    x = x(:);
    w0 = 2*pi*f0/fs;                    % notch angular frequency
    r  = 1 - (pi*bw/fs);                % pole radius (close to 1 = narrow)

    % Transfer function H(z) = (1 - 2cos(w0) z^-1 + z^-2)
    %                        / (1 - 2 r cos(w0) z^-1 + r^2 z^-2)
    b = [1, -2*cos(w0), 1];             % numerator (zeros on unit circle)
    a = [1, -2*r*cos(w0), r*r];         % denominator (poles at radius r)

    % Apply the difference equation (direct form I), sample by sample
    y = zeros(size(x));
    for n = 1:length(x)
        xn  = x(n);
        xn1 = 0; xn2 = 0; yn1 = 0; yn2 = 0;
        if n >= 2, xn1 = x(n-1); yn1 = y(n-1); end
        if n >= 3, xn2 = x(n-2); yn2 = y(n-2); end
        y(n) = b(1)*xn + b(2)*xn1 + b(3)*xn2 - a(2)*yn1 - a(3)*yn2;
    end
end

% SNR of a test signal relative to the clean reference (dB)
function s = snr_audio(test, ref)
    test = test(:); ref = ref(:);
    n = min(length(test), length(ref));
    test = test(1:n); ref = ref(1:n);
    sigPow = mean(ref.^2);
    errPow = mean((test - ref).^2);
    if errPow == 0, s = Inf; else, s = 10*log10(sigPow/errPow); end
end

% Hann window (own, no toolbox)
function w = hann_win(N)
    n = (0:N-1)';
    w = 0.5 - 0.5*cos(2*pi*n/(N-1));
end

% Simple spectrogram via STFT (own, no toolbox)
function simple_spectrogram(x, fs)
    x = x(:);
    win = 512; hop = 128;
    w = hann_win(win);
    nF = floor((length(x)-win)/hop) + 1;
    nFreq = win/2 + 1;
    S = zeros(nFreq, max(nF,1));
    tt = zeros(1, max(nF,1));
    for m = 1:nF
        idx = (m-1)*hop + (1:win);
        X = abs(fft(x(idx).*w));
        S(:,m) = X(1:nFreq);
        tt(m) = (idx(1)+win/2)/fs;
    end
    fAxis = (0:nFreq-1)*fs/win;
    imagesc(tt, fAxis/1000, 20*log10(S+eps)); axis xy;
    xlabel('Time, s'); ylabel('Frequency, kHz'); colorbar;
end

function outName = save_video_clip(vid, outFps, outName)
% vid has size of H x W x 3 x nFrames with values in [0, 1]
profiles = {'MPEG-4', 'Motion JPEG AVI', 'Uncompressed AVI'};
vw = [];
chosenProfile = '';

for p = profiles
    try
        vw = VideoWriter(outName, p{1});
        chosenProfile = p{1};
        if ~strcmp(p{1}, 'Uncompressed AVI')
            vw.Quality = 95;
        end
        break;
    catch
        vw = [];
    end
end

if isempty(vw)
    error('Sry didnt work');
end

% AVI format
[folder, baseName, ext] = fileparts(outName);
if ~strcmpi(vw.FileFormat, 'mp4') && strcmpi(ext, '.mp4')
    outName = fullfile(folder, [baseName '.avi']);
    delete(vw);
    vw = VideoWriter(outName, chosenProfile);
    if ~strcmp(chosenProfile, 'Uncompressed AVI')
        vw.Quality = 95;
    end
end

vw.FrameRate = outFps;
open(vw);

nF = size(vid, 4);
for f = 1:nF
    frameUint8 = uint8(min(max(vid(:, :, :, f), 0), 1) * 255);
    writeVideo(vw, frameUint8);
end

close(vw);
end

function y = normalize_audio(x)
% Normaliz
maxVal = max(abs(x(:)));
if maxVal > 1
    y = x / maxVal;
else
    y = x;
end
end