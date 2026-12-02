const API_BASE = "/api";

document.addEventListener("DOMContentLoaded", () => {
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
  const guacUser = data.lifecycle && data.lifecycle.guac_username;
  const guacPass = data.lifecycle && data.lifecycle.guac_password;
  const onbStatus = document.getElementById("onbStatus");
  onbStatus.textContent = res.ok
    ? (guacUser
        // Shown once, right after creation - nothing stores this password
        // after this point, so this is HR's only chance to hand it over.
        ? `Employee #${data.employee_id} created, status: ${data.status}. ` +
          `Guacamole login - username: ${guacUser}, one-time password: ${guacPass} ` +
          `(they'll be asked to set their own password on first login)`
        : `Employee #${data.employee_id} created, status: ${data.status}`)
    : `Failed: ${data.error || JSON.stringify(data)}`;
  onbStatus.className = res.ok ? "status-ok" : "status-error";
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
  const offStatus = document.getElementById("offStatus");
  offStatus.textContent = res.ok
    ? `Employee #${data.employee_id} status: ${data.status}`
    : `Failed: ${data.error || JSON.stringify(data)}`;
  offStatus.className = res.ok ? "status-ok" : "status-error";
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
