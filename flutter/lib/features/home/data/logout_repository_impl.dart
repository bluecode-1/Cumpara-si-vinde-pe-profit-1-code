import 'package:dio/dio.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/network/api_call.dart';
import 'package:profitnet/features/home/domain/logout_repository.dart';

/// [LogoutRepository] on the REST API.
final class LogoutRepositoryImpl implements LogoutRepository {
  const LogoutRepositoryImpl(this._dio, {required this._logger});

  final Dio _dio;
  final AppLogger _logger;

  @override
  Future<void> logout() => apiCall(
    () => _dio.post<void>('/auth/logout'),
    operation: 'POST /auth/logout',
    logger: _logger,
  );
}
