import '../api_client.dart';

export '../api_client.dart' show SessionSuperseded;

/// Session identity for delayed work: the generation changes whenever the
/// signed-in credentials are replaced or cleared.
class SessionRepository {
  const SessionRepository._();

  static int get generation => ApiClient.instance.sessionGeneration;

  static bool isCurrent(int generation) =>
      ApiClient.instance.sessionGeneration == generation;
}
