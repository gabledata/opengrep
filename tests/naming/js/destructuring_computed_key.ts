const key = "a";
function read({ [key]: value = source(key) }) {
  return value;
}
