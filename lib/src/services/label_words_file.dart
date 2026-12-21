import '../models/label_words.dart';
import 'persistence/settings_file.dart';
import 'persistence/versioned_settings_file.dart'
    show versionedSettingsDocument;

/// The name a work's label words go under in a preset file — one kind
/// beside the palettes, the shortcuts and the papers, read by what the file
/// holds (each-labels-short-form-and-suffix-are-set-from-its-list: 「이거도
/// 내보낼수있게」, as one more kind of the one preset file).
const String labelWordsDocument = 'label_words.json';

const int _version = 1;

/// [words] as a preset file's text.
String labelWordsSettingsFile(LabelWords words) => encodeSettingsFile({
  labelWordsDocument: versionedSettingsDocument(_version, words.toJson()),
});

/// The label words [file] holds — null where it holds none this build
/// reads.
LabelWords? labelWordsIn(SettingsFile file) => readStoreDocument(
  file,
  labelWordsDocument,
  version: _version,
  read: LabelWords.fromJson,
);
