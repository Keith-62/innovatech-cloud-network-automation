const API_BASE = "/api";
// Replace with the k3s node's public IP + NodePort (see outputs.tf: k3s_node_public_ip),
// e.g. "http://1.2.3.4:30090/guacamole/".
const GUACAMOLE_URL = "http://REPLACE_WITH_K3S_NODE_IP:30090/guacamole/";

document.addEventListener("DOMContentLoaded", () => {
  document.getElementById("desktopLink").href = GUACAMOLE_URL;
  loadEmployees();
});

async function onboard() {
  const name = document.getElementById("onbName").value;
  const department = document.getElementById("onbDept").value;
  const job_role = document.getElementById("onbRole").value;
  const res = await fetch(`${API_BASE}/onboard`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name, department, job_role }),
  });
  const data = await res.json();
  document.getElementById("onbStatus").textContent = res.ok
    ? `Employee #${data.employee_id} created, status: ${data.status}`
    : `Failed: ${data.error || JSON.stringify(data)}`;
  loadEmployees();
}

async function offboard() {
  const employee_id = document.getElementById("offId").value;
  const res = await fetch(`${API_BASE}/offboard`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ employee_id }),
  });
  const data = await res.json();
  document.getElementById("offStatus").textContent = res.ok
    ? `Employee #${data.employee_id} status: ${data.status}`
    : `Failed: ${data.error || JSON.stringify(data)}`;
  loadEmployees();
}

async function loadEmployees() {
  const res = await fetch(`${API_BASE}/employees`);
  if (!res.ok) return;
  const data = await res.json();
  const list = document.getElementById("employeeList");
  list.innerHTML = data
    .map((e) => `<li>#${e.id} ${e.name} - ${e.department} (${e.job_role || "n/a"}) - ${e.status}</li>`)
    .join("");
}
