import 'dart:io';

enum Language { english, other, unsure }

/// Tells English from what the English model writes when it hears something
/// else. In English at least nine in ten of its words are in the dictionary;
/// in Malayalam at most six. See docs/MODELS.md.
class EnglishWords {
  EnglishWords(String dictionary, Iterable<String> names)
    : _known = {
        for (final line in File(dictionary).readAsLinesSync())
          // "word" or "word(2)", then how it sounds.
          line.split(_afterWord).first,
        for (final name in names) ..._split(name),
      };

  static final _afterWord = RegExp(r'[ (]');
  static final _word = RegExp("[a-z']+");
  static const _enough = .75;

  final Set<String> _known;

  static Iterable<String> _split(String text) =>
      _word.allMatches(text.toLowerCase()).map((m) => m[0]!);

  Language judge(Iterable<String> heard, double seconds) {
    final words = [for (final w in heard) ..._split(w)];
    final known = words.where(_known.contains).length;
    final fits = known >= _enough * words.length;
    if (words.length >= 3 && !fits) return Language.other;
    // Malayalam often gives far fewer words than were said.
    if (seconds >= 3 && words.length < seconds) return Language.unsure;
    return fits ? Language.english : Language.unsure;
  }
}
