// Throwaway file for testing the review panel.
export function average(values) {
  if (values.length === 0) throw new RangeError("average of an empty array");
  let sum = 0;
  for (let i = 0; i < values.length; i++) sum += values[i];
  return sum / values.length;
}

export function newest(items) {
  if (items.length === 0) return undefined;
  return items.reduce((a, b) => (b.time > a.time ? b : a)).name;
}
