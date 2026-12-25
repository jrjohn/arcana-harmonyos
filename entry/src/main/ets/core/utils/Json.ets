/**
 * JSON.parse for data that may contain personal data. The engine's own error message quotes part of
 * the text it could not parse, and error messages end up in the log, so it is replaced.
 * @param what names the data in the error message
 */
export function parseJson<T>(text: string, what: string): T {
  try {
    return JSON.parse(text) as T;
  } catch {
    throw new Error(`${what} is not valid JSON`);
  }
}
