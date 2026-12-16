import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'resume_phone.g.dart';

/// The phone number (E.164) to resume with: set at start-up when, without a
/// session, a number was saved no more than 24 hours ago (spec 7.5). The
/// router then opens on the Phone step, which shows the number filled in.
/// `null` otherwise, and again once the code has been verified.
@Riverpod(keepAlive: true)
class ResumePhone extends _$ResumePhone {
  @override
  String? build() => null;

  void set(String? phone) => state = phone;
}
