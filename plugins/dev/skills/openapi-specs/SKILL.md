---
name: openapi-specs
description: Reference guide for OpenAPI specification best practices, naming conventions, and expressing complex REST API patterns like polymorphism, enums, file uploads, and server-sent events. Use when writing or improving OpenAPI specs to ensure they follow established conventions and generate quality SDKs.
---

# Writing OpenAPI Specs

Reference for OpenAPI best practices and conventions. This skill provides guidance on taste, conventions, and grey areas not covered by the OpenAPI specification itself, such as:

- Improving operation naming and organization
- Expressing complex data types (enums, polymorphism, nullable)
- Handling file uploads, streaming, or server-sent events
- Making specs more code-gen friendly
- Understanding reusability patterns (components vs inline)

## Core Principles

### Naming Conventions

**Operation IDs**: Use lowercase with underscores, following `resource_action` pattern:

```yaml
# Good
operationId: users_list
operationId: users_get
operationId: users_create

# Avoid
operationId: GetApiV1Users    # Auto-generated, not semantic
```

**Component Names**: Use PascalCase for schemas, parameters, and other reusable components:

```yaml
components:
  schemas:
    UserProfile: # PascalCase
    OrderHistory: # PascalCase
  parameters:
    PageLimit: # PascalCase
```

**Tags**: Use lowercase with hyphens for machine-friendly tags:

```yaml
tags:
  - name: user-management
    description: Operations for managing users
  - name: order-processing
    description: Operations for processing orders
```

For more details, see [references/operations.md](references/operations.md) and [references/components.md](references/components.md).

### Documentation Standards

**Use CommonMark**: All `description` fields support CommonMark syntax for rich formatting:

```yaml
description: |
  Retrieves a user by ID.

  ## Authorization
  Requires `users:read` scope.

  ## Rate Limits
  - 100 requests per minute per API key
  - 1000 requests per hour per IP
```

**Be Specific**: Provide actionable information, not generic descriptions:

```yaml
# Good
description: Returns a paginated list of active users, ordered by creation date (newest first)

# Avoid
description: Gets users
```

**Use `examples` over `example`**: The plural `examples` field provides better SDK generation:

```yaml
# Good
examples:
  basic_user:
    value:
      id: 123
      name: "John Doe"
  admin_user:
    value:
      id: 456
      name: "Jane Admin"
      role: admin

# Avoid single example
example:
  id: 123
  name: "John Doe"
```

For more details, see [references/examples.md](references/examples.md).

### Reusability

**Create components for**:

- Schemas used in multiple operations
- Common parameters (pagination, filtering)
- Common responses (errors, success patterns)
- Security schemes

**Keep inline for**:

- Operation-specific request bodies
- Unique response shapes
- One-off parameters

```yaml
# Reusable schema
components:
  schemas:
    User:
      type: object
      properties:
        id: { type: integer }
        name: { type: string }

# Reference it
paths:
  /users/{id}:
    get:
      responses:
        "200":
          content:
            application/json:
              schema:
                $ref: "#/components/schemas/User"
```

For more details, see [references/components.md](references/components.md).

## Complex Patterns Quick Reference

Common challenging patterns with examples: enums, polymorphism (`oneOf`/`allOf`/`anyOf`), discriminators, nullable types, file uploads, and server-sent events.

See [references/patterns.md](references/patterns.md) for examples and links to detailed guidance.

## Field Reference

Detailed guidance for each major OpenAPI field:

- **Operations**: Operation IDs, methods, tags, deprecation → [references/operations.md](references/operations.md)
- **Schemas**: Data types, polymorphism, enums, nullable → [references/schemas.md](references/schemas.md)
- **Parameters**: Path, query, header, cookie parameters → [references/parameters.md](references/parameters.md)
- **Request Bodies**: Content types, file uploads, encoding → [references/request-bodies.md](references/request-bodies.md)
- **Responses**: Status codes, streaming, error patterns → [references/responses.md](references/responses.md)
- **Components**: Reusable definitions, organization → [references/components.md](references/components.md)
- **Security**: Authentication schemes, scopes, granular control → [references/security.md](references/security.md)
- **Examples**: Single and multiple examples, placement → [references/examples.md](references/examples.md)
- **Patterns**: Enums, polymorphism, nullable, file uploads, SSE → [references/patterns.md](references/patterns.md)
- **SDK Generation**: Writing code-gen-friendly specs → [references/sdk-generation.md](references/sdk-generation.md)

## SDK Generation Considerations

Key rules: always define `operationId`, provide rich `examples`, be explicit about `required` fields, use discriminators with `oneOf`, and document error responses.

See [references/sdk-generation.md](references/sdk-generation.md) for detailed guidance and examples.

## Common Pitfalls

**Don't**:

- Use generic descriptions like "Gets data" or "Returns object"
- Mix naming conventions (pick one style and stick to it)
- Forget `operationId` (causes auto-generated names)
- Use `example` when you mean `examples` (plural is better)
- Make everything required (be thoughtful about optional fields)
- Inline everything (use components for reusability)
- Reference everything (inline simple one-off schemas)
- Forget to document error responses
- Use magic numbers without explanation
- Omit content types (be explicit)

**Do**:

- Provide actionable, specific descriptions
- Use consistent naming patterns throughout
- Define clear `operationId` for every operation
- Use `examples` (plural) with named examples
- Carefully consider required vs optional fields
- Balance reusability with clarity
- Document all expected responses (success and errors)
- Explain constraints and validation rules
- Be explicit about content types and formats
