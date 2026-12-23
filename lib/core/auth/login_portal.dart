import 'app_role.dart';

bool isFrontDeskOnly(Set<AppRole> roles) =>
    roles.isNotEmpty && roles.every((role) => role == AppRole.receptionist);
