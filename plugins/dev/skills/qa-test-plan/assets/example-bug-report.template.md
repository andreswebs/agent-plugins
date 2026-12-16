# BUG-234: [Contact Form] Submission allowed with empty email field

**Severity:** High
**Priority:** P1
**Type:** Functional
**Status:** Open

## Environment

| Property    | Value                           |
| ----------- | ------------------------------- |
| **OS**      | macOS 14.2                      |
| **Browser** | Chrome 120                      |
| **Device**  | Desktop                         |
| **Build**   | v2.5.0-rc1                      |
| **URL**     | https://app.example.com/contact |

## Description

The contact form allows submission when the email field is left empty. No validation error is shown. This results in contact requests without a reply-to address.

## Steps to Reproduce

1. Navigate to https://app.example.com/contact
2. Fill in Name: "Test User"
3. Leave Email field empty
4. Fill in Message: "Test message"
5. Click "Submit" button

## Expected Behavior

Form submission should be blocked. An inline validation error should appear: "Email is required."

## Actual Behavior

Form submits successfully. Confirmation message "Thanks for reaching out!" appears. No validation error shown.

## Impact

| Aspect             | Details                                   |
| ------------------ | ----------------------------------------- |
| **Users Affected** | All users submitting the contact form     |
| **Frequency**      | Every time                                |
| **Data Impact**    | Contact requests missing reply-to address |
| **Workaround**     | None — users don't see an error           |
