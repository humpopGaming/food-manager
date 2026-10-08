import 'dart:convert';

/// True only for the server's own "Household not found." problem response (HTTP 404, from
/// `HouseholdsController`/`HouseholdItemsController`): the shared copy of a list does not exist
/// on that server. Not true for any other 404 — API Gateway also answers 404 for a wrong address
/// or an older server, which says nothing about the household — nor for a non-404 status.
bool isHouseholdNotFoundResponse(int statusCode, String body) {
  if (statusCode != 404) return false;
  try {
    final Object? decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> && decoded['title'] == 'Household not found.';
  } on FormatException {
    return false;
  }
}
