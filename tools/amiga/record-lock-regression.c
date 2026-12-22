/* Build: m68k-amigaos-gcc -noixemul -O2 -o record-lock record-lock-regression.c
 * Run on a directory volume with a one-byte file named "data". */
#include <dos/dosextens.h>
#include <dos/record.h>
#include <proto/dos.h>
#include <proto/exec.h>
#include <stdio.h>

static const char *check_record_lock(BPTR holder, BPTR waiter, struct MsgPort *reply)
{
    struct FileHandle *fh = BADDR(waiter);
    struct StandardPacket packet = {0};
    struct DosPacket *request = &packet.sp_Pkt;
    LONG released;

    if (!LockRecord(holder, 0, 1, REC_EXCLUSIVE_IMMED, 0))
        return "initial lock failed";

    /* Send both requests to the same handler port so the waiting lock
     * reaches the queue before the unlock, without a timing delay. */
    request->dp_Link = &packet.sp_Msg;
    packet.sp_Msg.mn_Node.ln_Name = (char *)request;
    request->dp_Type = ACTION_LOCK_RECORD;
    request->dp_Arg1 = fh->fh_Arg1;
    request->dp_Arg3 = 1;   /* one byte at offset zero */
    request->dp_Arg4 = REC_EXCLUSIVE;
    request->dp_Arg5 = 2 * TICKS_PER_SECOND;
    SendPkt(request, fh->fh_Type, reply);
    released = UnLockRecord(holder, 0, 1);
    WaitPort(reply);
    GetMsg(reply);

    if (!released)
        return "holder could not unlock";
    if (!request->dp_Res1)
        return "queued lock returned failure";
    if (LockRecord(holder, 0, 1, REC_EXCLUSIVE_IMMED, 0) || IoErr() != ERROR_LOCK_COLLISION)
        return "expected collision with waiter";
    if (!UnLockRecord(waiter, 0, 1))
        return "waiter could not unlock";
    if (!LockRecord(holder, 0, 1, REC_EXCLUSIVE_IMMED, 0))
        return "holder could not reacquire lock";

    /* A timed-out request must leave the original lock intact. */
    if (LockRecord(waiter, 0, 1, REC_EXCLUSIVE, 10) || IoErr() != ERROR_LOCK_TIMEOUT)
        return "expected lock timeout";
    if (!UnLockRecord(holder, 0, 1))
        return "timeout lost the original lock";
    return NULL;
}

int main(void)
{
    BPTR holder = Open("data", MODE_OLDFILE);
    BPTR waiter = Open("data", MODE_OLDFILE);
    struct MsgPort *reply = CreateMsgPort();
    const char *error = "could not open data twice or create reply port";

    if (holder && waiter && reply)
        error = check_record_lock(holder, waiter, reply);
    if (reply)
        DeleteMsgPort(reply);
    if (waiter)
        Close(waiter);
    if (holder)
        Close(holder);
    puts(error ? error : "PASS");
    return error ? RETURN_FAIL : RETURN_OK;
}
