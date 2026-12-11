/// The Format module's value (출력 UI v10): one serializable object holding
/// the container+codec for video, the still format for images, and the
/// shared channel/background/quality knobs. The preset, the queue job and
/// the dialog all carry this — the module owns its own serialization.
library;

/// Whether the selection currently points at the video or the image group
/// of the picker (both groups stay visible; the chosen chip decides).
enum ExportMediaKind {
  video,
  still;

  String get jsonValue => name;

  static ExportMediaKind fromJson(Object? json) => switch (json) {
    'still' => ExportMediaKind.still,
    _ => ExportMediaKind.video,
  };
}

/// The movie files the app writes. GIF joined as the user named it (I-152,
/// 유저 2026-11-03: 「동영상 출력? 에 gif 추가 … 아무튼 형식으로 새롭게 gif를
/// 넣고싶음」) — a film of frames, written as the others are, with no sound.
enum ExportVideoContainer {
  mp4,
  mov,
  gif;

  String get jsonValue => name;

  String get label => switch (this) {
    ExportVideoContainer.mp4 => 'MP4',
    ExportVideoContainer.mov => 'MOV',
    ExportVideoContainer.gif => 'GIF',
  };

  String get fileExtension => switch (this) {
    ExportVideoContainer.mp4 => 'mp4',
    ExportVideoContainer.mov => 'mov',
    ExportVideoContainer.gif => 'gif',
  };

  /// Whether the file holds the film's sound beside its pictures: a GIF
  /// has nowhere to put it.
  bool get carriesSound => this != ExportVideoContainer.gif;

  static ExportVideoContainer fromJson(Object? json) => switch (json) {
    'mov' => ExportVideoContainer.mov,
    'gif' => ExportVideoContainer.gif,
    _ => ExportVideoContainer.mp4,
  };
}

/// The confirmed lineup (v10): MP4 = H.264 · H.265, MOV = H.264(경량) +
/// ProRes Proxy/LT/422/HQ/4444(α). ProRes is MOV-only; H.265 is MP4-only.
/// A GIF is its own one way of packing a picture (I-152), and nothing else.
enum ExportVideoCodec {
  h264,
  h265,
  proresProxy,
  proresLt,
  prores422,
  proresHq,
  prores4444,
  gif;

  String get jsonValue => name;

  String get label => switch (this) {
    ExportVideoCodec.h264 => 'H.264',
    ExportVideoCodec.h265 => 'H.265',
    ExportVideoCodec.proresProxy => 'ProRes Proxy',
    ExportVideoCodec.proresLt => 'ProRes LT',
    ExportVideoCodec.prores422 => 'ProRes 422',
    ExportVideoCodec.proresHq => 'ProRes HQ',
    ExportVideoCodec.prores4444 => 'ProRes 4444',
    ExportVideoCodec.gif => 'GIF',
  };

  bool get isProRes => switch (this) {
    ExportVideoCodec.h264 || ExportVideoCodec.h265 || ExportVideoCodec.gif =>
      false,
    _ => true,
  };

  /// Whether a bitrate can be asked of it: the H.26x pair's. ProRes holds
  /// its profile's rate, and a GIF is as large as its pictures make it.
  bool get takesBitrate =>
      this == ExportVideoCodec.h264 || this == ExportVideoCodec.h265;

  /// 4444 and a GIF carry alpha — a GIF's a clear colour of its palette;
  /// every other codec is opaque.
  bool get supportsAlpha =>
      this == ExportVideoCodec.prores4444 || this == ExportVideoCodec.gif;

  bool allowedIn(ExportVideoContainer container) => switch (this) {
    ExportVideoCodec.h264 => container != ExportVideoContainer.gif,
    ExportVideoCodec.h265 => container == ExportVideoContainer.mp4,
    ExportVideoCodec.gif => container == ExportVideoContainer.gif,
    _ => container == ExportVideoContainer.mov,
  };

  /// The codecs the picker lists for [container], lineup order.
  static List<ExportVideoCodec> codecsFor(ExportVideoContainer container) => [
    for (final codec in ExportVideoCodec.values)
      if (codec.allowedIn(container)) codec,
  ];

  static ExportVideoCodec fromJson(Object? json) {
    for (final codec in ExportVideoCodec.values) {
      if (codec.jsonValue == json) {
        return codec;
      }
    }
    return ExportVideoCodec.h264;
  }
}

/// How a GIF finds the colours of its palette: an OCTREE keeps each colour
/// exact while a picture holds no more than the palette does — cel paint
/// is flat colours; a NEURAL net learns them near, smoother over a
/// gradient; BLACK AND WHITE is two, by brightness.
enum ExportGifReduction {
  octree,
  neural,
  blackWhite;

  String get jsonValue => name;

  /// Whether the palette is as large as it is asked to be: black and white
  /// is two whatever is asked.
  bool get takesColorCount => this != ExportGifReduction.blackWhite;

  static ExportGifReduction fromJson(Object? json) {
    for (final reduction in ExportGifReduction.values) {
      if (reduction.jsonValue == json) {
        return reduction;
      }
    }
    return ExportGifReduction.octree;
  }
}

/// How a GIF spreads what its palette cannot say over the pixels around:
/// not at all, or by one of the error-diffusion kernels named for who
/// made them.
enum ExportGifDither {
  none,
  floydSteinberg,
  stucki,
  atkinson;

  String get jsonValue => name;

  static ExportGifDither fromJson(Object? json) {
    for (final dither in ExportGifDither.values) {
      if (dither.jsonValue == json) {
        return dither;
      }
    }
    return ExportGifDither.floydSteinberg;
  }
}

const int exportGifFewestColors = 2;
const int exportGifMostColors = 256;

/// The most times a GIF is asked to play on the bar; zero plays forever.
const int exportGifMostPlays = 10;

/// What a GIF is asked of beyond its pictures (I-152 · 유저 2026-11-03:
/// 「색처리든 뭐든 gif에대한 세부설정가능한거 두고싶어」): how its palette is
/// found and how large it is, how what it cannot say is spread, and how
/// many times it plays. Whether it keeps a clear colour is the format's
/// channels, as a PNG's is ([ExportFormatSelection.channels]).
///
/// ⚠️My call, not the user's: what is offered is what the app's GIF writer
/// can do — Photoshop's GIF also asks a dither AMOUNT, interlacing and a
/// lossy pass, none of which it writes. The defaults are the GIF as it
/// first landed (octree, 256, Floyd–Steinberg, forever) — the octree
/// because the neural net wrote a flat red frame grey (the pins' 4×2,
/// measured 2026-11-03).
class ExportGifSettings {
  const ExportGifSettings({
    this.reduction = ExportGifReduction.octree,
    this.colors = exportGifMostColors,
    this.dither = ExportGifDither.floydSteinberg,
    this.plays = 0,
  });

  final ExportGifReduction reduction;

  /// [exportGifFewestColors]–[exportGifMostColors] (clamped on write).
  final int colors;

  final ExportGifDither dither;

  /// How many times the film plays; zero plays it forever.
  /// 0–[exportGifMostPlays] (clamped on write).
  final int plays;

  ExportGifSettings copyWith({
    ExportGifReduction? reduction,
    int? colors,
    ExportGifDither? dither,
    int? plays,
  }) => ExportGifSettings(
    reduction: reduction ?? this.reduction,
    colors: (colors ?? this.colors).clamp(
      exportGifFewestColors,
      exportGifMostColors,
    ),
    dither: dither ?? this.dither,
    plays: (plays ?? this.plays).clamp(0, exportGifMostPlays),
  );

  Map<String, dynamic> toJson() => {
    if (reduction != ExportGifReduction.octree)
      'reduction': reduction.jsonValue,
    if (colors != exportGifMostColors) 'colors': colors,
    if (dither != ExportGifDither.floydSteinberg) 'dither': dither.jsonValue,
    if (plays != 0) 'plays': plays,
  };

  static ExportGifSettings fromJson(Object? json) {
    final map = json is Map ? json : const <String, Object?>{};
    return const ExportGifSettings().copyWith(
      reduction: ExportGifReduction.fromJson(map['reduction']),
      colors: (map['colors'] as num?)?.round(),
      dither: ExportGifDither.fromJson(map['dither']),
      plays: (map['plays'] as num?)?.round(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExportGifSettings &&
          other.reduction == reduction &&
          other.colors == colors &&
          other.dither == dither &&
          other.plays == plays;

  @override
  int get hashCode => Object.hash(reduction, colors, dither, plays);
}

/// The lineup's order is this order. BMP · TGA · TIFF · WEBP joined as the
/// user named them (I-117, 유저 2026-10-21: 「새 출력형식으로서 BMP TGA TIFF
/// WEBP」).
enum ExportStillFormat {
  png,
  jpg,
  psd,
  bmp,
  tga,
  tiff,
  webp;

  String get jsonValue => name;

  String get label => switch (this) {
    ExportStillFormat.png => 'PNG',
    ExportStillFormat.jpg => 'JPG',
    ExportStillFormat.psd => 'PSD',
    ExportStillFormat.bmp => 'BMP',
    ExportStillFormat.tga => 'TGA',
    ExportStillFormat.tiff => 'TIFF',
    ExportStillFormat.webp => 'WEBP',
  };

  String get fileExtension => jsonValue;

  /// JPG has no alpha; every other format chooses via [ExportChannels].
  bool get supportsAlpha => this != ExportStillFormat.jpg;

  static ExportStillFormat fromJson(Object? json) {
    for (final format in ExportStillFormat.values) {
      if (format.jsonValue == json) {
        return format;
      }
    }
    return ExportStillFormat.png;
  }
}

/// RGBA(투명)/RGB 선택 — RGB면 배경색이 깔리고 파일에 알파 채널이 없다(PNG 는
/// 색 형식 2, F-335). JPG = RGB 고정.
enum ExportChannels {
  rgba,
  rgb;

  String get jsonValue => name;

  static ExportChannels fromJson(Object? json) => switch (json) {
    'rgb' => ExportChannels.rgb,
    _ => ExportChannels.rgba,
  };
}

/// How a TIFF's strips are packed — every one loses nothing; they differ in
/// size and in time only (I-214-Q1 = 1, 유저 2026-12-10 「업계에 흔한 것만」:
/// After Effects' LZW, Harmony's None/LZW).
enum ExportTiffCompression {
  none,
  lzw,
  deflate;

  String get jsonValue => name;

  /// The TIFF Compression tag's value for it.
  int get tag => switch (this) {
    ExportTiffCompression.none => 1,
    ExportTiffCompression.lzw => 5,
    ExportTiffCompression.deflate => 8,
  };

  static ExportTiffCompression fromJson(Object? json) {
    for (final compression in ExportTiffCompression.values) {
      if (compression.jsonValue == json) {
        return compression;
      }
    }
    return ExportTiffCompression.deflate;
  }
}

/// How a still file that keeps alpha keeps its colour: as it is (straight)
/// or multiplied by its alpha (I-214-Q1 = 1 — After Effects' Straight /
/// Premultiplied, TVPaint's NoPreMultiply / PreMultiply).
enum ExportAlphaKind {
  straight,
  premultiplied;

  String get jsonValue => name;

  static ExportAlphaKind fromJson(Object? json) => switch (json) {
    'premultiplied' => ExportAlphaKind.premultiplied,
    _ => ExportAlphaKind.straight,
  };
}

const int defaultExportBackgroundArgb = 0xFFFFFFFF;
const int defaultExportJpgQuality = 90;

/// How hard a PNG is deflated, zlib's own levels: 1 the fastest, 9 the
/// smallest — the picture the same at every one (I-214-Q1 = 1). 6, zlib's
/// default, is what every PNG was deflated at before it was asked.
const int exportPngFastest = 1;
const int exportPngSmallest = 9;
const int defaultExportPngLevel = 6;

/// A lossy WebP's quality, 1–100 — libwebp's own scale. 75 is cwebp's own
/// default (`-q 75`): 저장 12-10, I-214-Q2 = 1, as the JPG's 90 stands apart
/// — the two encoders' scales are not one.
const int defaultExportWebpQuality = 75;

class ExportFormatSelection {
  /// The const form stores the fields verbatim — the defaults are a legal
  /// combination by construction. Every mutating path ([copyWith],
  /// [fromJson]) re-normalizes, so an illegal pair (H.265+MOV, JPG+RGBA)
  /// never survives a write.
  const ExportFormatSelection({
    this.kind = ExportMediaKind.video,
    this.container = ExportVideoContainer.mp4,
    this.videoCodec = ExportVideoCodec.h264,
    this.stillFormat = ExportStillFormat.png,
    this.channels = ExportChannels.rgba,
    this.backgroundArgb = defaultExportBackgroundArgb,
    this.jpgQuality = defaultExportJpgQuality,
    this.videoBitrateMbps = 0,
    this.gif = const ExportGifSettings(),
    this.tgaRunLength = true,
    this.tiffCompression = ExportTiffCompression.deflate,
    this.pngLevel = defaultExportPngLevel,
    this.alphaKind = ExportAlphaKind.straight,
    this.webpLossy = false,
    this.webpQuality = defaultExportWebpQuality,
  });

  final ExportMediaKind kind;
  final ExportVideoContainer container;
  final ExportVideoCodec videoCodec;
  final ExportStillFormat stillFormat;

  /// Meaningful for the formats that keep alpha ([offersAlpha]); everything
  /// else resolves to RGB (see [effectiveChannels]).
  final ExportChannels channels;

  /// The backing color when the output has no alpha (RGB stills, JPG).
  final int backgroundArgb;

  /// 1–100 (clamped on write).
  final int jpgQuality;

  /// 0 = automatic (the encoder's own budget); otherwise a target in Mbps.
  final int videoBitrateMbps;

  /// What a GIF is asked of ([ExportGifSettings]) — kept whatever is
  /// chosen, as the JPG's quality is.
  final ExportGifSettings gif;

  /// Whether a TGA is run-length compressed (I-214-Q1 = 1). ↩️Always, with
  /// no option (I-117, 10-21) — the default still.
  final bool tgaRunLength;

  /// How a TIFF's strips are packed. ↩️Deflate always (I-117) — the
  /// default still.
  final ExportTiffCompression tiffCompression;

  /// How hard a PNG is deflated, [exportPngFastest]–[exportPngSmallest]
  /// (clamped on write).
  final int pngLevel;

  /// How a still that keeps alpha keeps its colour — asked only of those
  /// ([offersAlphaKind]).
  final ExportAlphaKind alphaKind;

  /// Whether a WebP is lossy (I-214-Q2 = 1, 유저 2026-12-10: 「libwebp 를
  /// 엔진에 넣는다」). ↩️Lossless always, with no option — the default still.
  final bool webpLossy;

  /// A lossy WebP's quality, 1–100 (clamped on write) — kept whatever is
  /// chosen, as the JPG's quality is.
  final int webpQuality;

  bool get isVideo => kind == ExportMediaKind.video;
  bool get isStill => kind == ExportMediaKind.still;

  /// Whether the chosen format can keep alpha, so [channels] is asked of
  /// it: every still but a JPG, ProRes 4444 and a GIF.
  ///
  /// 🗣️I-152-Q1 (유저 2026-11-04): 「채널 행을 보인다」 · 「다 프로앱급으로
  /// 설정가능하게하는게 목표」 — ↩️ProRes 4444 kept alpha by its name (v10,
  /// 「4444(α)」) and was asked nothing, beside a GIF that was.
  bool get offersAlpha =>
      isVideo ? videoCodec.supportsAlpha : stillFormat.supportsAlpha;

  /// The channels the output actually gets: the choice where the format
  /// can keep alpha ([offersAlpha]), opaque everywhere else.
  ExportChannels get effectiveChannels =>
      offersAlpha ? channels : ExportChannels.rgb;

  bool get wantsAlpha => effectiveChannels == ExportChannels.rgba;

  /// Whether [alphaKind] is asked of the choice: a still written with its
  /// alpha — but a PSD, whose layers the format keeps straight.
  bool get offersAlphaKind =>
      isStill && wantsAlpha && stillFormat != ExportStillFormat.psd;

  /// Whether the file's colour is multiplied by its alpha ([alphaKind],
  /// where it is asked).
  bool get premultipliesAlpha =>
      offersAlphaKind && alphaKind == ExportAlphaKind.premultiplied;

  /// Whether the file this writes holds sound: a movie whose container has
  /// room for it ([ExportVideoContainer.carriesSound]).
  bool get carriesSound => isVideo && container.carriesSound;

  /// Whether the file keeps the rows its picture is laid up of apart: a
  /// PSD's (I-117).
  bool get keepsRowsApart => isStill && stillFormat == ExportStillFormat.psd;

  /// The output file extension for the current choice.
  String get fileExtension =>
      isVideo ? container.fileExtension : stillFormat.fileExtension;

  ExportFormatSelection copyWith({
    ExportMediaKind? kind,
    ExportVideoContainer? container,
    ExportVideoCodec? videoCodec,
    ExportStillFormat? stillFormat,
    ExportChannels? channels,
    int? backgroundArgb,
    int? jpgQuality,
    int? videoBitrateMbps,
    ExportGifSettings? gif,
    bool? tgaRunLength,
    ExportTiffCompression? tiffCompression,
    int? pngLevel,
    ExportAlphaKind? alphaKind,
    bool? webpLossy,
    int? webpQuality,
  }) => normalized(
    kind: kind ?? this.kind,
    container: container ?? this.container,
    videoCodec: videoCodec ?? this.videoCodec,
    stillFormat: stillFormat ?? this.stillFormat,
    channels: channels ?? this.channels,
    backgroundArgb: backgroundArgb ?? this.backgroundArgb,
    jpgQuality: jpgQuality ?? this.jpgQuality,
    videoBitrateMbps: videoBitrateMbps ?? this.videoBitrateMbps,
    gif: gif ?? this.gif,
    tgaRunLength: tgaRunLength ?? this.tgaRunLength,
    tiffCompression: tiffCompression ?? this.tiffCompression,
    pngLevel: pngLevel ?? this.pngLevel,
    alphaKind: alphaKind ?? this.alphaKind,
    webpLossy: webpLossy ?? this.webpLossy,
    webpQuality: webpQuality ?? this.webpQuality,
  );

  /// Legalizes a combination: a codec outside its container snaps to that
  /// container's first (H.264 in MP4 and MOV, GIF in a GIF), quality/bitrate
  /// clamp to their ranges. Channel
  /// legality lives in [effectiveChannels] so the RGBA preference survives
  /// a round trip through JPG and back to PNG.
  static ExportFormatSelection normalized({
    ExportMediaKind kind = ExportMediaKind.video,
    ExportVideoContainer container = ExportVideoContainer.mp4,
    ExportVideoCodec videoCodec = ExportVideoCodec.h264,
    ExportStillFormat stillFormat = ExportStillFormat.png,
    ExportChannels channels = ExportChannels.rgba,
    int backgroundArgb = defaultExportBackgroundArgb,
    int jpgQuality = defaultExportJpgQuality,
    int videoBitrateMbps = 0,
    ExportGifSettings gif = const ExportGifSettings(),
    bool tgaRunLength = true,
    ExportTiffCompression tiffCompression = ExportTiffCompression.deflate,
    int pngLevel = defaultExportPngLevel,
    ExportAlphaKind alphaKind = ExportAlphaKind.straight,
    bool webpLossy = false,
    int webpQuality = defaultExportWebpQuality,
  }) => ExportFormatSelection(
    kind: kind,
    container: container,
    videoCodec: videoCodec.allowedIn(container)
        ? videoCodec
        : ExportVideoCodec.codecsFor(container).first,
    stillFormat: stillFormat,
    channels: channels,
    backgroundArgb: backgroundArgb,
    jpgQuality: jpgQuality.clamp(1, 100),
    videoBitrateMbps: videoBitrateMbps < 0 ? 0 : videoBitrateMbps,
    gif: gif.copyWith(),
    tgaRunLength: tgaRunLength,
    tiffCompression: tiffCompression,
    pngLevel: pngLevel.clamp(exportPngFastest, exportPngSmallest),
    alphaKind: alphaKind,
    webpLossy: webpLossy,
    webpQuality: webpQuality.clamp(1, 100),
  );

  Map<String, dynamic> toJson() => {
    if (kind != ExportMediaKind.video) 'kind': kind.jsonValue,
    if (container != ExportVideoContainer.mp4)
      'container': container.jsonValue,
    if (videoCodec != ExportVideoCodec.h264)
      'videoCodec': videoCodec.jsonValue,
    if (stillFormat != ExportStillFormat.png)
      'stillFormat': stillFormat.jsonValue,
    if (channels != ExportChannels.rgba) 'channels': channels.jsonValue,
    if (backgroundArgb != defaultExportBackgroundArgb)
      'backgroundArgb': backgroundArgb,
    if (jpgQuality != defaultExportJpgQuality) 'jpgQuality': jpgQuality,
    if (videoBitrateMbps != 0) 'videoBitrateMbps': videoBitrateMbps,
    if (gif != const ExportGifSettings()) 'gif': gif.toJson(),
    if (!tgaRunLength) 'tgaRunLength': false,
    if (tiffCompression != ExportTiffCompression.deflate)
      'tiffCompression': tiffCompression.jsonValue,
    if (pngLevel != defaultExportPngLevel) 'pngLevel': pngLevel,
    if (alphaKind != ExportAlphaKind.straight) 'alphaKind': alphaKind.jsonValue,
    if (webpLossy) 'webpLossy': true,
    if (webpQuality != defaultExportWebpQuality) 'webpQuality': webpQuality,
  };

  static ExportFormatSelection fromJson(Map<String, dynamic> json) =>
      normalized(
        kind: ExportMediaKind.fromJson(json['kind']),
        container: ExportVideoContainer.fromJson(json['container']),
        videoCodec: ExportVideoCodec.fromJson(json['videoCodec']),
        stillFormat: ExportStillFormat.fromJson(json['stillFormat']),
        channels: ExportChannels.fromJson(json['channels']),
        backgroundArgb:
            (json['backgroundArgb'] as num?)?.toInt() ??
            defaultExportBackgroundArgb,
        jpgQuality:
            (json['jpgQuality'] as num?)?.round() ?? defaultExportJpgQuality,
        videoBitrateMbps: (json['videoBitrateMbps'] as num?)?.round() ?? 0,
        gif: ExportGifSettings.fromJson(json['gif']),
        tgaRunLength: json['tgaRunLength'] != false,
        tiffCompression: ExportTiffCompression.fromJson(
          json['tiffCompression'],
        ),
        pngLevel:
            (json['pngLevel'] as num?)?.round() ?? defaultExportPngLevel,
        alphaKind: ExportAlphaKind.fromJson(json['alphaKind']),
        webpLossy: json['webpLossy'] == true,
        webpQuality:
            (json['webpQuality'] as num?)?.round() ?? defaultExportWebpQuality,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExportFormatSelection &&
          other.kind == kind &&
          other.container == container &&
          other.videoCodec == videoCodec &&
          other.stillFormat == stillFormat &&
          other.channels == channels &&
          other.backgroundArgb == backgroundArgb &&
          other.jpgQuality == jpgQuality &&
          other.videoBitrateMbps == videoBitrateMbps &&
          other.gif == gif &&
          other.tgaRunLength == tgaRunLength &&
          other.tiffCompression == tiffCompression &&
          other.pngLevel == pngLevel &&
          other.alphaKind == alphaKind &&
          other.webpLossy == webpLossy &&
          other.webpQuality == webpQuality;

  @override
  int get hashCode => Object.hash(
    kind,
    container,
    videoCodec,
    stillFormat,
    channels,
    backgroundArgb,
    jpgQuality,
    videoBitrateMbps,
    gif,
    tgaRunLength,
    tiffCompression,
    pngLevel,
    alphaKind,
    webpLossy,
    webpQuality,
  );

  @override
  String toString() =>
      'ExportFormatSelection('
      '${isVideo ? '${container.label} ${videoCodec.label}' : stillFormat.label}'
      ')';
}
