/**
 * Languages of the app, as in lib/l10n/app_languages.dart. The template check
 * in firestore.rules (validNotificationTemplate) holds the same list.
 */
export const LANGUAGES: readonly string[] = ["en", "hi", "gu", "mr", "bn", "ta", "te", "kn", "ml", "pa", "or", "as"];
/** The code when it is a language of the app, otherwise English. */
export const languageOr = (value: unknown): string => LANGUAGES.includes(value as string) ? value as string : "en";
