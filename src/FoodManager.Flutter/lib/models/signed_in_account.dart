/// The sign-in providers a Food Manager account can use (spec 030). Lower-case values match the
/// server's `provider` strings.
class SignInProvider {
  const SignInProvider._();

  static const String google = 'google';
  static const String microsoft = 'microsoft';
  static const String amazon = 'amazon';
  static const String email = 'email';

  /// The human name shown in the UI.
  static String displayName(String provider) {
    switch (provider) {
      case google:
        return 'Google';
      case microsoft:
        return 'Microsoft';
      case amazon:
        return 'Amazon';
      case email:
        return 'Email';
      default:
        return provider;
    }
  }
}

/// One way the signed-in account can sign in. [id] is the server's opaque handle used to remove it.
class SignInMethodInfo {
  const SignInMethodInfo({required this.id, required this.provider, this.email, this.addedAt});

  final String id;
  final String provider;

  /// The address the provider showed (for email, the address itself); null when withheld.
  final String? email;
  final DateTime? addedAt;

  /// "Provider · address", or just the provider name when the provider showed no address.
  String get label {
    final String name = SignInProvider.displayName(provider);
    final String? address = email;
    return address == null || address.isEmpty ? name : '$name · $address';
  }

  factory SignInMethodInfo.fromJson(Map<String, dynamic> json) => SignInMethodInfo(
        id: (json['id'] as String?) ?? '',
        provider: (json['provider'] as String?) ?? '',
        email: json['email'] as String?,
        addedAt: json['addedAt'] == null ? null : DateTime.tryParse(json['addedAt'] as String),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'provider': provider,
        'email': email,
        'addedAt': addedAt?.toUtc().toIso8601String(),
      };
}

/// The account the app is signed in to: display details and its sign-in methods. Cached locally so
/// Settings can show "Signed in as ..." while offline; the session token itself lives only in
/// secure storage, never here.
class SignedInAccount {
  const SignedInAccount({this.email, this.name, this.methods = const <SignInMethodInfo>[]});

  final String? email;
  final String? name;
  final List<SignInMethodInfo> methods;

  /// What "Signed in as" shows: the account address, else the first method's address, else a provider name.
  String get displayName {
    final String? primary = email;
    if (primary != null && primary.isNotEmpty) return primary;
    for (final SignInMethodInfo m in methods) {
      final String? address = m.email;
      if (address != null && address.isNotEmpty) return address;
    }
    if (name != null && name!.isNotEmpty) return name!;
    return methods.isEmpty ? 'your account' : SignInProvider.displayName(methods.first.provider);
  }

  factory SignedInAccount.fromJson(Map<String, dynamic> json) => SignedInAccount(
        email: json['email'] as String?,
        name: json['name'] as String?,
        methods: ((json['methods'] as List<dynamic>?) ?? <dynamic>[])
            .map((dynamic m) => SignInMethodInfo.fromJson(m as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'email': email,
        'name': name,
        'methods': methods.map((SignInMethodInfo m) => m.toJson()).toList(),
      };
}

/// A successful sign-in: the new session token and the account it belongs to.
class SignInResult {
  const SignInResult({required this.sessionToken, required this.account, this.created = false});

  final String sessionToken;
  final SignedInAccount account;
  final bool created;
}

/// What the server tells the app when a method just proved belongs to a *different* account
/// (`409 belongs_to_other_account`). Nothing has moved yet: the user must confirm the merge.
class MergeOffer {
  const MergeOffer({
    required this.ticket,
    this.otherEmail,
    this.otherProviders = const <String>[],
    this.otherAlexaLinked = false,
    this.otherHasVoiceList = false,
    this.currentAlexaLinked = false,
    this.currentHasVoiceList = false,
  });

  /// Opaque, single use, valid ~10 minutes.
  final String ticket;
  final String? otherEmail;
  final List<String> otherProviders;
  final bool otherAlexaLinked;
  final bool otherHasVoiceList;
  final bool currentAlexaLinked;
  final bool currentHasVoiceList;

  /// Both accounts have an Alexa link or a voice list, so the current account's are kept.
  bool get currentWins =>
      (currentAlexaLinked && otherAlexaLinked) || (currentHasVoiceList && otherHasVoiceList);

  factory MergeOffer.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> other = (json['otherAccount'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final Map<String, dynamic> current = (json['currentAccount'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    return MergeOffer(
      ticket: (json['mergeTicket'] as String?) ?? '',
      otherEmail: other['email'] as String?,
      otherProviders: ((other['providers'] as List<dynamic>?) ?? <dynamic>[]).cast<String>(),
      otherAlexaLinked: (other['alexaLinked'] as bool?) ?? false,
      otherHasVoiceList: (other['hasVoiceList'] as bool?) ?? false,
      currentAlexaLinked: (current['alexaLinked'] as bool?) ?? false,
      currentHasVoiceList: (current['hasVoiceList'] as bool?) ?? false,
    );
  }
}

/// The outcome of adding a sign-in method to the signed-in account: it was attached
/// ([methods] is the new list), or it belongs to another account ([mergeOffer]).
class AddMethodResult {
  const AddMethodResult.added(List<SignInMethodInfo> this.methods) : mergeOffer = null;
  const AddMethodResult.merge(MergeOffer this.mergeOffer) : methods = null;

  final List<SignInMethodInfo>? methods;
  final MergeOffer? mergeOffer;

  bool get needsMerge => mergeOffer != null;
}
