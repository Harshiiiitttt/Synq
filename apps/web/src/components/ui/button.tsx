import type { ComponentProps } from "react";
import { cva, type VariantProps } from "class-variance-authority";

export const buttonVariants = cva("ui-button", {
  variants: {
    variant: {
      primary: "ui-button-primary",
      secondary: "ui-button-secondary",
      outline: "ui-button-outline",
      ghost: "ui-button-ghost",
    },
    size: {
      default: "ui-button-default",
      icon: "ui-button-icon",
    },
  },
  defaultVariants: { variant: "secondary", size: "default" },
});

type ButtonProps = ComponentProps<"button"> & VariantProps<typeof buttonVariants>;

export function Button({ variant, size, className, type = "button", ...props }: ButtonProps) {
  return (
    <button data-slot="button" className={buttonVariants({ variant, size, className })} type={type} {...props} />
  );
}
