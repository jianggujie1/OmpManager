declare module "qrcode-terminal" {
  export interface GenerateOptions {
    small?: boolean;
  }
  export function generate(text: string, options?: GenerateOptions, callback?: (qr: string) => void): void;
  export function setErrorLevel(error: "L" | "M" | "Q" | "H"): void;
}
