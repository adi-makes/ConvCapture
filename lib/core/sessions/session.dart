/// `consent` sessions are drafts: nothing has been recorded yet. `recorded` ones
/// wait for their transcript, or are getting it now.
enum SessionState { consent, recording, recorded, ready, failed }

class Person {
  const Person({
    required this.id,
    required this.name,
    this.agreedAt,
    this.hasVoice = false,
  });

  factory Person.fromJson(Map<String, dynamic> j) => Person(
    id: j['id'] as String,
    name: j['name'] as String,
    agreedAt: j['agreedAt'] == null
        ? null
        : DateTime.parse(j['agreedAt'] as String),
    hasVoice: j['hasVoice'] as bool? ?? false,
  );

  final String id;
  final String name;
  final DateTime? agreedAt;
  final bool hasVoice;

  bool get agreed => agreedAt != null;

  Person named(String name) =>
      Person(id: id, name: name, agreedAt: agreedAt, hasVoice: hasVoice);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'agreedAt': agreedAt?.toIso8601String(),
    'hasVoice': hasVoice,
  };
}

class Session {
  const Session({
    required this.id,
    required this.createdAt,
    this.name,
    this.state = SessionState.consent,
    this.people = const [],
    this.marks = const [],
    this.duration = Duration.zero,
    this.recovered = false,
    this.attempts = 0,
  });

  factory Session.fromJson(Map<String, dynamic> j) => Session(
    id: j['id'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String),
    name: j['name'] as String?,
    state: SessionState.values.byName(j['state'] as String),
    people: [
      for (final p in j['people'] as List)
        Person.fromJson(p as Map<String, dynamic>),
    ],
    marks: [
      for (final m in j['marks'] as List) Duration(milliseconds: m as int),
    ],
    duration: Duration(milliseconds: j['durationMs'] as int),
    recovered: j['recovered'] as bool? ?? false,
    attempts: j['attempts'] as int? ?? 0,
  );

  final String id;
  final DateTime createdAt;

  /// Given by the user. Without one, the time is shown instead.
  final String? name;
  final SessionState state;
  final List<Person> people;

  /// Marked moments, as positions in the audio file.
  final List<Duration> marks;
  final Duration duration;

  /// The app was killed while recording and the audio was rescued.
  final bool recovered;

  /// Transcription runs that began and saved nothing. Stops a recording that
  /// crashes the app from doing so at every launch.
  final int attempts;

  bool get finished =>
      state != SessionState.consent && state != SessionState.recording;

  /// The one rule that unlocks the microphone.
  bool get everyoneAgreed => people.isNotEmpty && people.every((p) => p.agreed);

  Session copyWith({
    String? name,
    SessionState? state,
    List<Person>? people,
    List<Duration>? marks,
    Duration? duration,
    bool? recovered,
    int? attempts,
  }) => Session(
    id: id,
    createdAt: createdAt,
    name: name ?? this.name,
    state: state ?? this.state,
    people: people ?? this.people,
    marks: marks ?? this.marks,
    duration: duration ?? this.duration,
    recovered: recovered ?? this.recovered,
    attempts: attempts ?? this.attempts,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'name': name,
    'state': state.name,
    'people': [for (final p in people) p.toJson()],
    'marks': [for (final m in marks) m.inMilliseconds],
    'durationMs': duration.inMilliseconds,
    'recovered': recovered,
    'attempts': attempts,
  };
}
