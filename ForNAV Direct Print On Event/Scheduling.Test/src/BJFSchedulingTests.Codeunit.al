namespace BradFullwood.ForNAV.Tests;

using BradFullwood.ForNAV.Core;
using System.Environment;
using System.Reflection;

// Run in a disposable company with no printers, first without Logging and then with it enabled.
codeunit 77608 "BJF Scheduling Tests"
{
    Subtype = Test;
    TestPermissions = NonRestrictive;
    InherentPermissions = x;
    Permissions = tabledata "BJF Automatic Printing" = i,
                  tabledata "BJF Report Set" = i;

    var
        RejectionErr: Label 'Synthetic scheduler rejection.', Locked = true;
        RollbackErr: Label 'Roll back the synthetic operation.', Locked = true;
        ExpectedErr: Label 'Not scheduled. %1', Locked = true, Comment = '%1 = synthetic scheduler rejection';

    [Test]
    [TransactionModel(TransactionModel::AutoRollback)]
    internal procedure RejectionPersistsOriginalError()
    var
        PrintBuffer: Record "BJF Print Buffer";
        Fault: Codeunit "BJF Scheduling Fault";
        Reason: Text;
    begin
        Reason := PadStr(this.RejectionErr, MaxStrLen(PrintBuffer."Error Message") + 100, 'x');
        Fault.Reject(Reason, false);
        BindSubscription(Fault);

        this.QueueReport(PrintBuffer);

        this.AssertRejected(PrintBuffer, Reason);
        Fault.AssertNotification(PrintBuffer."Error Message");
        this.AssertLogCount(PrintBuffer, 1);
    end;

    [Test]
    [TransactionModel(TransactionModel::AutoRollback)]
    internal procedure NotificationErrorDoesNotAbortPosting()
    var
        PrintBuffer: Record "BJF Print Buffer";
        Fault: Codeunit "BJF Scheduling Fault";
    begin
        Fault.Reject(this.RejectionErr, true);
        BindSubscription(Fault);

        this.QueueReport(PrintBuffer);

        this.AssertRejected(PrintBuffer, this.RejectionErr);
        Fault.AssertNotification(PrintBuffer."Error Message");
    end;

    [Test]
    [TransactionModel(TransactionModel::AutoRollback)]
    internal procedure SuccessfulCreationSchedulesOneTask()
    var
        PrintBuffer: Record "BJF Print Buffer";
    begin
        this.QueueReport(PrintBuffer);
        this.AssertScheduled(PrintBuffer);
    end;

    [Test]
    [TransactionModel(TransactionModel::AutoRollback)]
    internal procedure RollbackRemovesFailureAndTask()
    var
        FailedBuffer: Record "BJF Print Buffer";
        PendingBuffer: Record "BJF Print Buffer";
        WrongErrorErr: Label 'The operation failed before the deliberate rollback.';
    begin
        asserterror this.QueueBothAndAbort(FailedBuffer, PendingBuffer);
        if GetLastErrorText() <> this.RollbackErr then
            Error(WrongErrorErr);

        this.AssertRolledBack(FailedBuffer);
        this.AssertRolledBack(PendingBuffer);
        this.AssertLogCount(FailedBuffer, 0);
    end;

    // Force the outer error only after both preconditions have been observed in the same transaction.
    local procedure QueueBothAndAbort(var FailedBuffer: Record "BJF Print Buffer"; var PendingBuffer: Record "BJF Print Buffer")
    var
        Fault: Codeunit "BJF Scheduling Fault";
    begin
        Fault.Reject(this.RejectionErr, false);
        BindSubscription(Fault);
        this.QueueReport(FailedBuffer);
        UnbindSubscription(Fault);
        this.AssertRejected(FailedBuffer, this.RejectionErr);
        this.AssertLogCount(FailedBuffer, 1);

        this.QueueReport(PendingBuffer);
        this.AssertScheduled(PendingBuffer);
        Error(this.RollbackErr);
    end;

    // Use the real queue entry point. A new report set is its own fictional source.
    local procedure QueueReport(var PrintBuffer: Record "BJF Print Buffer")
    var
        ReportSet: Record "BJF Report Set";
        Rule: Record "BJF Automatic Printing";
        PrintManagement: Codeunit "BJF Print Management";
        Source: RecordRef;
        BufferCountErr: Label 'Expected exactly one buffer for the synthetic source.';
    begin
        ReportSet.Validate("No.", Format(CreateGuid()));
        ReportSet.Insert(false);
        Rule.Validate("Report Set No.", ReportSet."No.");
        Rule.Validate("Trigger No.", 'SYNTHETIC');
        Rule.Validate(Sequence, '1');
        // Validate would require a real report. This fixture must never render anything.
#pragma warning disable PC0037
        Rule."Report ID" := -1;
#pragma warning restore PC0037
        Rule.Insert(false);
        Source.GetTable(ReportSet);

        PrintManagement.QueuePrintReports(Source, Rule."Report Set No.", Rule."Trigger No.");

        PrintBuffer.SetRange("Source Record", Source.RecordId());
        if not PrintBuffer.Find('-') then
            Error(BufferCountErr);
        if PrintBuffer.Next() <> 0 then
            Error(BufferCountErr);
    end;

    local procedure AssertRejected(PrintBuffer: Record "BJF Print Buffer"; Reason: Text)
    begin
        PrintBuffer.TestField(Status, PrintBuffer.Status::Failed);
        PrintBuffer.TestField("Error Message", CopyStr(StrSubstNo(this.ExpectedErr, Reason), 1, MaxStrLen(PrintBuffer."Error Message")));
        this.AssertTaskCount(PrintBuffer, 0);
    end;

    local procedure AssertScheduled(PrintBuffer: Record "BJF Print Buffer")
    begin
        PrintBuffer.TestField(Status, PrintBuffer.Status::Pending);
        PrintBuffer.TestField("Error Message", '');
        this.AssertTaskCount(PrintBuffer, 1);
    end;

    local procedure AssertTaskCount(PrintBuffer: Record "BJF Print Buffer"; Expected: Integer)
    var
        ScheduledTask: Record "Scheduled Task";
        TaskCountErr: Label 'Expected %1 scheduled tasks for the synthetic buffer.', Comment = '%1 = expected count';
    begin
        ScheduledTask.SetRange(Company, CompanyName());
        ScheduledTask.SetRange(Record, PrintBuffer.RecordId());
        if ScheduledTask.Count() <> Expected then
            Error(TaskCountErr, Expected);
        if Expected = 1 then begin
            ScheduledTask.SetLoadFields(ScheduledTask."Run Codeunit", ScheduledTask."Failure Codeunit", ScheduledTask."Is Ready");
            if not ScheduledTask.FindFirst() then
                Error(TaskCountErr, Expected);
            ScheduledTask.TestField("Run Codeunit", Codeunit::"BJF Scheduled Task Runner");
            ScheduledTask.TestField("Failure Codeunit", Codeunit::"BJF Task Scheduling");
            ScheduledTask.TestField("Is Ready", true);
        end;
    end;

    local procedure AssertRolledBack(PrintBuffer: Record "BJF Print Buffer")
    var
        StoredBuffer: Record "BJF Print Buffer";
        Source: RecordRef;
        RollbackFailedErr: Label 'The source or print buffer survived rollback.';
    begin
        PrintBuffer.TestField("Entry No.");
        StoredBuffer.SetLoadFields(StoredBuffer."Entry No.");
        Source := PrintBuffer."Source Record".GetRecord();
        Source.SetLoadFields(1); // BJF Report Set."No."
        if StoredBuffer.Get(PrintBuffer."Entry No.") or Source.Get(PrintBuffer."Source Record") then
            Error(RollbackFailedErr);
        this.AssertTaskCount(PrintBuffer, 0);
    end;

    // A dependency on Logging would prevent running the same tests with Core alone.
    // Only the failure notification logs the buffer RecordId. Insert logs use the source RecordId.
    local procedure AssertLogCount(PrintBuffer: Record "BJF Print Buffer"; Expected: Integer)
    var
        TableMetadata: Record "Table Metadata";
        LogEntry: RecordRef;
        LogCountErr: Label 'Expected %1 failure logs for the synthetic buffer.', Comment = '%1 = expected count';
    begin
        TableMetadata.SetLoadFields(TableMetadata.ID);
        if not TableMetadata.Get(77520) then
            exit;
        LogEntry.Open(TableMetadata.ID);
        LogEntry.Field(10).SetRange(PrintBuffer.RecordId()); // BJF Log Entry."Source Record ID"
        if LogEntry.Count() <> Expected then
            Error(LogCountErr, Expected);
    end;
}
