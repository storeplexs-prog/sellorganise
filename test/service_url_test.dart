import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/otp.dart';

void main() {
  test('marketplace actions go to the cloud, codes stay on the mail service', () {
    expect(serviceUrlFor('api_check'), marketServiceUrl);
    expect(serviceUrlFor('api_fk_labels'), marketServiceUrl);
    expect(serviceUrlFor('send'), mailServiceUrl);
    expect(serviceUrlFor('reset'), mailServiceUrl);
  });
}
