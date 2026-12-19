use anyhow::{ensure, Result};
use std::{
    mem::size_of,
    ptr::{null, null_mut},
};
use windows_sys::Win32::{
    NetworkManagement::IpHelper::*,
    System::{JobObjects::*, Threading::GetCurrentProcess},
};

pub fn contain() -> Result<()> {
    // Hold the only non-inherited job handle until service exit.
    unsafe {
        let job = CreateJobObjectW(null(), null());
        ensure!(!job.is_null(), "job creation failed");
        let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        ensure!(
            SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                (&raw const limits).cast(),
                size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32
            ) != 0
                && AssignProcessToJobObject(job, GetCurrentProcess()) != 0,
            "cannot contain child processes"
        );
    }
    Ok(())
}
pub fn verify(pid: u32, local: u16, peer: u16) -> Result<()> {
    let mut size = 0;
    unsafe {
        GetExtendedTcpTable(null_mut(), &mut size, 0, 2, TCP_TABLE_OWNER_PID_ALL, 0);
        let mut table = vec![0u32; size as usize / 4 + 1];
        ensure!(
            GetExtendedTcpTable(
                table.as_mut_ptr().cast(),
                &mut size,
                0,
                2,
                TCP_TABLE_OWNER_PID_ALL,
                0
            ) == 0,
            "cannot inspect QEMU peer"
        );
        let rows = std::slice::from_raw_parts(
            table.as_ptr().add(1).cast::<MIB_TCPROW_OWNER_PID>(),
            table[0] as usize,
        );
        ensure!(
            rows.iter().any(|r| r.dwOwningPid == pid
                && r.dwLocalPort == peer.to_be() as u32
                && r.dwRemotePort == local.to_be() as u32
                && r.dwLocalAddr == 0x0100007f
                && r.dwRemoteAddr == 0x0100007f),
            "wrong QEMU peer"
        );
    }
    Ok(())
}
