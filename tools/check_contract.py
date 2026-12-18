#!/usr/bin/env python3
"""Checks the shared API contract.

  * api/openapi.yaml parses, every $ref resolves and operationIds are unique;
  * every file in api/fixtures validates against the schema of the response it stands for;
  * the shared test vectors in api/test-vectors are well formed;
  * every schema, parameter and response under components is used;
  * error responses follow the rules in the info description (401 on authenticated operations, 404 with a path
    parameter, 422 on mutating operations, 409 with an Idempotency-Key, 403 with a step-up token), money-moving
    operations require an Idempotency-Key, and every problem `code` in the fixtures is listed in info.x-error-codes.

Requires: pyyaml, jsonschema. Run from anywhere: `python3 tools/check_contract.py`.
"""
import json
import pathlib
import sys

import yaml
from jsonschema import Draft202012Validator

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = ROOT / "api" / "openapi.yaml"
FIXTURES = ROOT / "api" / "fixtures"
VECTORS = ROOT / "api" / "test-vectors"

# Fixture file -> the operation and status it is a response for.
FIXTURE_RESPONSES = {
    "auth_otp_request.202.json": ("requestOtp", "202"),
    "auth_otp_verify.200.json": ("verifyOtp", "200"),
    "auth_refresh.200.json": ("refreshToken", "200"),
    "categories.200.json": ("listCategories", "200"),
    "me.new.200.json": ("getMe", "200"),
    "me.onboarded.200.json": ("getMe", "200"),
    "me_consents.200.json": ("listConsents", "200"),
    "problem_otp_invalid.422.json": ("verifyOtp", "422"),
    "problem_rate_limited.429.json": ("requestOtp", "429"),
}
HTTP_METHODS = {"get", "put", "post", "delete", "patch", "head", "options"}
# Operations that must require an Idempotency-Key.
MONEY_MOVING = {"createPayment", "confirmHandover", "acceptOffer", "confirmReceipt", "cancelTransaction", "openDispute"}
# Mutating operations exempt from the 422 rule (no body and no precondition to validate).
NO_VALIDATION = {"logout"}

errors = []


def fail(message):
    errors.append(message)


def escape(token):
    return token.replace("~", "~0").replace("/", "~1")


def resolve(doc, pointer):
    node = doc
    for token in pointer.lstrip("#/").split("/"):
        node = node[token.replace("~1", "/").replace("~0", "~")]
    return node


def walk_refs(node, path=""):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "$ref" and isinstance(value, str):
                yield path, value
            else:
                yield from walk_refs(value, f"{path}/{key}")
    elif isinstance(node, list):
        for index, value in enumerate(node):
            yield from walk_refs(value, f"{path}/{index}")


def response_schema_pointer(doc, operations, operation_id, status):
    path, method = operations[operation_id]
    pointer = f"#/paths/{escape(path)}/{method}/responses/{status}"
    response = resolve(doc, pointer)
    if "$ref" in response:
        pointer = response["$ref"]
        response = resolve(doc, pointer)
    for media_type in response["content"]:
        return f"{pointer}/content/{escape(media_type)}/schema"
    raise KeyError(f"{operation_id} {status} has no content")


def check_error_responses(doc):
    parameters = doc.get("components", {}).get("parameters", {})
    for path, item in doc["paths"].items():
        for method, operation in item.items():
            if method not in HTTP_METHODS:
                continue
            operation_id = operation.get("operationId", f"{method.upper()} {path}")
            names, has_path_parameter = set(), False
            for parameter in operation.get("parameters", []):
                if "$ref" in parameter:
                    name = parameter["$ref"].rsplit("/", 1)[-1]
                    names.add(name)
                    parameter = parameters.get(name, {})
                has_path_parameter |= parameter.get("in") == "path"
            responses = {str(code) for code in operation.get("responses", {})}
            expected = set()
            if operation.get("security", doc.get("security")) != []:
                expected.add("401")
            if has_path_parameter:
                expected.add("404")
            if method != "get" and operation_id not in NO_VALIDATION:
                expected.add("422")
            if names & {"IdempotencyKey", "IdempotencyKeyRequired"}:
                expected.add("409")
            if "StepUpToken" in names:
                expected.add("403")
            for code in sorted(expected - responses):
                fail(f"{operation_id}: missing {code} response")
            if "default" not in responses:
                fail(f"{operation_id}: missing default response")
            if operation_id in MONEY_MOVING and "IdempotencyKeyRequired" not in names:
                fail(f"{operation_id}: money-moving operation must require Idempotency-Key")


def main():
    doc = yaml.safe_load(SPEC.read_text(encoding="utf-8"))

    for where, ref in walk_refs(doc):
        if not ref.startswith("#/"):
            fail(f"{where}: only local $refs are expected, found {ref}")
            continue
        try:
            resolve(doc, ref)
        except (KeyError, TypeError):
            fail(f"{where}: dangling $ref {ref}")

    operations = {}
    for path, item in doc["paths"].items():
        for method, operation in item.items():
            if method not in HTTP_METHODS:
                continue
            operation_id = operation.get("operationId")
            if not operation_id:
                fail(f"{method.upper()} {path}: missing operationId")
            elif operation_id in operations:
                fail(f"duplicate operationId {operation_id}")
            else:
                operations[operation_id] = (path, method)

    used = {ref for _, ref in walk_refs(doc)}
    for kind in ("schemas", "parameters", "responses"):
        for name in doc.get("components", {}).get(kind, {}):
            if f"#/components/{kind}/{name}" not in used:
                fail(f"components/{kind}/{name} is defined but never used")

    check_error_responses(doc)
    error_codes = doc["info"].get("x-error-codes", {})
    if not error_codes:
        fail("info.x-error-codes is missing")

    fixture_files = sorted(p.name for p in FIXTURES.glob("*.json"))
    for name in fixture_files:
        if name not in FIXTURE_RESPONSES:
            fail(f"api/fixtures/{name}: add it to FIXTURE_RESPONSES in tools/check_contract.py")
    for name, (operation_id, status) in FIXTURE_RESPONSES.items():
        file = FIXTURES / name
        if not file.exists():
            fail(f"api/fixtures/{name}: listed in FIXTURE_RESPONSES but missing")
            continue
        try:
            pointer = response_schema_pointer(doc, operations, operation_id, status)
        except KeyError as error:
            fail(f"api/fixtures/{name}: no schema for {operation_id} {status} ({error})")
            continue
        schema = dict(doc)
        schema["$ref"] = pointer
        validator = Draft202012Validator(schema, format_checker=Draft202012Validator.FORMAT_CHECKER)
        instance = json.loads(file.read_text(encoding="utf-8"))
        for problem in validator.iter_errors(instance):
            location = "/".join(str(part) for part in problem.absolute_path) or "(root)"
            fail(f"api/fixtures/{name}: {location}: {problem.message}")
        if status[0] in "45" and instance.get("status") != int(status):
            fail(f"api/fixtures/{name}: body status {instance.get('status')} differs from {status}")
        if status[0] in "45" and instance.get("code") not in error_codes:
            fail(f"api/fixtures/{name}: code {instance.get('code')} is not listed in info.x-error-codes")

    vector_files = sorted(VECTORS.glob("*.json"))
    if not vector_files:
        fail("api/test-vectors: no vector files found")
    for file in vector_files:
        data = json.loads(file.read_text(encoding="utf-8"))
        cases = data.get("cases")
        if not isinstance(cases, list) or not cases:
            fail(f"api/test-vectors/{file.name}: `cases` must be a non-empty list")
            continue
        for index, case in enumerate(cases):
            if not isinstance(case.get("input"), str) or "normalized" not in case:
                fail(f"api/test-vectors/{file.name}: case {index} needs `input` and `normalized`")
            elif case["normalized"] is not None and not isinstance(case["normalized"], str):
                fail(f"api/test-vectors/{file.name}: case {index} `normalized` must be a string or null")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(f"\n{len(errors)} contract problem(s).", file=sys.stderr)
        return 1
    print(
        f"Contract OK: {len(operations)} operations, {len(fixture_files)} fixtures, "
        f"{len(vector_files)} vector files."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
