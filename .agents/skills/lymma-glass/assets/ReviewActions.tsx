"use client";

import { Button, Stepper } from "glisse";

type Props = {
  reps: number;
  busy: boolean;
  error?: string;
  onChange: (next: number) => void;
  onConfirm: (reps: number) => void;
};

// 仅供 React 交互稿。父级持有同一份次数，失败时保留修订值。
export function ReviewActions({ reps, busy, error, onChange, onConfirm }: Props) {
  const valid = Number.isSafeInteger(reps) && reps > 0;
  return (
    <div role="group" aria-label="核对次数" aria-busy={busy}>
      <output aria-live="polite">{reps} 次</output>
      <Stepper
        aria-label="实际完成次数"
        min={0}
        step={1}
        value={reps}
        disabled={busy}
        onValueChange={onChange}
      />
      {error && <p role="alert">{error}</p>}
      <Button
        variant="filled"
        loading={busy}
        disabled={busy || !valid}
        onClick={() => onConfirm(reps)}
      >
        {busy ? "正在保存" : error ? "重试保存" : "保存这一组"}
      </Button>
    </div>
  );
}
