import 'package:dio/dio.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/core/network/request_destination.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Public downloads use no session storage, credentials or auth retries.
class PublicHttpClient {
  new(AppEnvironment environment, {HttpClientAdapter? adapter})
    : _dio = Dio(
        BaseOptions(
          baseUrl: environment.apiBaseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
        ),
      ) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
    _dio.interceptors.add(
      RequestDestination(
        environment.apiBaseUrl,
        public: true,
        allowHttp: environment.env == AppEnv.dev,
      ),
    );
  }

  final Dio _dio;

  Future<List<int>> getBytes(String path) async {
    try {
      final response = await _dio.get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      return response.data ?? const [];
    } on Object catch (error) {
      throw toAppFailure(error);
    }
  }

  void close() => _dio.close(force: true);
}

final publicHttpClientProvider = Provider<PublicHttpClient>((ref) {
  final client = PublicHttpClient(ref.watch(appEnvironmentProvider));
  ref.onDispose(client.close);
  return client;
});
