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
    // SAFETY: CreateJobObjectW creates a new anonymous job handle owned by this process;
    // `limits` is initialized and outlives SetInformationJobObject; GetCurrentProcess returns
    // the valid pseudo-handle for this process.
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
    // SAFETY: First call queries required byte size with null buffer; second call writes into
    // `table` of at least `size` bytes, and `count` is bounds-checked against `table` before
    // constructing the slice of MIB_TCPROW_OWNER_PID entries.
    unsafe {
        GetExtendedTcpTable(null_mut(), &mut size, 0, 2, TCP_TABLE_OWNER_PID_ALL, 0);
        let mut table = vec![0u32; (size as usize).div_ceil(4).max(1)];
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
        let count = table[0] as usize;
        let needed = size_of::<u32>()
            .saturating_add(count.saturating_mul(size_of::<MIB_TCPROW_OWNER_PID>()));
        ensure!(
            needed <= table.len() * size_of::<u32>(),
            "corrupt TCP table"
        );
        let rows =
            std::slice::from_raw_parts(table.as_ptr().add(1).cast::<MIB_TCPROW_OWNER_PID>(), count);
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::{TcpListener, TcpStream};

    #[test]
    fn verifies_own_loopback_peer_and_rejects_mismatch() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let local = listener.local_addr().unwrap().port();
        let client = TcpStream::connect(("127.0.0.1", local)).unwrap();
        let (_accepted, peer_addr) = listener.accept().unwrap();
        let pid = std::process::id();
        assert!(verify(pid, local, peer_addr.port()).is_ok());
        assert!(verify(pid, local, peer_addr.port().wrapping_add(1)).is_err());
        drop(client);
    }
}
