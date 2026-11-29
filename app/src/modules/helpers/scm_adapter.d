module modules.helpers.scm_adapter;

import modules.helpers.model;
import std.format : format;

/// Declarative registration for a DevCentr-owned Windows Service / NSSM-managed daemon.
struct WatchedServiceSpec
{
    string id;
    string serviceName;
    string title;
    string shortDescription;
    string[] layers;
    HelperRole[] roles;
    string docsUrl;
}

/// Probe a Windows Service (native SCM or NSSM-backed) in read-only mode (no elevation required).
HelperEntry probeWindowsService(const ref WatchedServiceSpec spec)
{
    HelperEntry h;
    h.id = spec.id;
    h.title = spec.title;
    h.taxonomy = HelperTaxonomy(
        spec.layers.length ? spec.layers.dup : ["system/os"],
        [HelperRuntime.daemon],
        spec.roles.length ? spec.roles.dup : [HelperRole.coordinator]
    );
    h.shortDescription = spec.shortDescription;
    h.docsUrl = spec.docsUrl;

    version (Windows)
    {
        import core.sys.windows.windows;
        import std.utf : toUTF16z;

        SC_HANDLE scm = OpenSCManagerW(null, null, SC_MANAGER_CONNECT);
        if (scm is null)
        {
            h.health = HelperHealth.inactive;
            h.statusBadge = "SCM UNAVAILABLE";
            h.auditDetails ~= format("OpenSCManagerW failed (Win32 error %u).", GetLastError());
            return h;
        }
        scope (exit) CloseServiceHandle(scm);

        SC_HANDLE svc = OpenServiceW(scm, toUTF16z(spec.serviceName), SERVICE_QUERY_STATUS);
        if (svc is null)
        {
            DWORD err = GetLastError();
            if (err == ERROR_SERVICE_DOES_NOT_EXIST)
            {
                h.installed = false;
                h.health = HelperHealth.available;
                h.statusBadge = "AVAILABLE";
                h.auditDetails ~= "Windows Service '" ~ spec.serviceName ~ "' is not installed.";
            }
            else
            {
                h.health = HelperHealth.inactive;
                h.statusBadge = "ACCESS DENIED";
                h.auditDetails ~= format("OpenServiceW('%s') error %u.", spec.serviceName, err);
            }
            return h;
        }
        scope (exit) CloseServiceHandle(svc);

        h.installed = true;
        SERVICE_STATUS_PROCESS ssp;
        DWORD bytesNeeded = 0;
        if (!QueryServiceStatusEx(svc, SC_STATUS_TYPE.SC_STATUS_PROCESS_INFO,
                cast(LPBYTE)&ssp, ssp.sizeof, &bytesNeeded))
        {
            h.health = HelperHealth.damaged;
            h.statusBadge = "DAMAGED";
            h.problemSummary = "Unable to query Windows Service status.";
            h.auditDetails ~= format("QueryServiceStatusEx('%s') error %u.", spec.serviceName, GetLastError());
            return h;
        }

        h.auditDetails ~= format("Windows Service '%s' (SCM/NSSM) state=%u pid=%u exitCode=%u",
            spec.serviceName, ssp.dwCurrentState, ssp.dwProcessId, ssp.dwWin32ExitCode);

        if (ssp.dwCurrentState == SERVICE_RUNNING)
        {
            h.enabled = true;
            h.health = HelperHealth.healthy;
            h.statusBadge = "RUNNING";
        }
        else if (ssp.dwCurrentState == SERVICE_START_PENDING || ssp.dwCurrentState == SERVICE_CONTINUE_PENDING)
        {
            h.enabled = true;
            h.health = HelperHealth.alert;
            h.statusBadge = "STARTING";
            h.problemSummary = "Service is still starting.";
        }
        else if (ssp.dwWin32ExitCode != 0 && ssp.dwWin32ExitCode != ERROR_SERVICE_SPECIFIC_ERROR)
        {
            h.health = HelperHealth.damaged;
            h.statusBadge = "CRASHED";
            h.problemSummary = format("Service stopped with Win32 exit code %u.", ssp.dwWin32ExitCode);
        }
        else
        {
            h.health = HelperHealth.inactive;
            h.statusBadge = "STOPPED";
        }
    }
    else
    {
        h.health = HelperHealth.available;
        h.statusBadge = "WINDOWS ONLY";
    }
    return h;
}
