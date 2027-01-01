namespace BradFullwood.ForNAV.Core;

/// <summary>
/// Codeunit for scheduling tasks for print buffer records.
/// </summary>
/// <remarks>
/// Subscribes to Print Buffer inserts and schedules background tasks via TaskScheduler.
/// Also serves as the failure codeunit — OnRun is called by the platform when the task runner fails.
/// </remarks>
codeunit 77504 "BJF Task Scheduling"
{
    InherentPermissions = x;
    Access = Public;
    TableNo = "BJF Print Buffer";

    [EventSubscriber(ObjectType::Table, Database::"BJF Print Buffer", OnAfterInsertEvent, '', false, false)]
    local procedure ScheduleTaskForPrintBuffer(var Rec: Record "BJF Print Buffer"; RunTrigger: Boolean)
    var
        TaskId: Guid;
        NotScheduledErr: Label 'Not scheduled. %1', Comment = '%1 = original task creation error';
    begin
        if not RunTrigger then
            exit;

        if Rec.Status <> Enum::"BJF Print Buffer Status"::Pending then
            exit;

        // The platform failure codeunit only runs for tasks that were created.
        if not this.TryCreateScheduledTask(Rec, TaskId) then begin
            this.HandleTaskFailure(Rec, StrSubstNo(NotScheduledErr, GetLastErrorText()));
            exit;
        end;
#if BJF_ISOLATED_SCHEDULER
        // BC can prohibit AL inserts inside try functions. Persist only accepted requests.
        this.OnTestTaskAccepted(TaskId);
#endif
    end;

    [TryFunction]
    local procedure TryCreateScheduledTask(var PrintBuffer: Record "BJF Print Buffer"; var TaskId: Guid)
#if BJF_ISOLATED_SCHEDULER
    var
        NoTestTaskErr: Label 'The test scheduler did not return a simulated task ID.';
#endif
    begin
        // TaskScheduler has no test mode. Exclude the platform call entirely in the disposable build.
#if BJF_ISOLATED_SCHEDULER
        this.OnCreateTestTask(TaskId,
#else
        TaskId := TaskScheduler.CreateTask(
#endif
            Codeunit::"BJF Scheduled Task Runner",
            Codeunit::"BJF Task Scheduling", // This codeunit handles failures via OnRun
            true, // IsReady
            CompanyName(),
            CurrentDateTime() + 5000, // 5 second delay for transaction commit safety
            PrintBuffer.RecordId()
        );
#if BJF_ISOLATED_SCHEDULER
        if IsNullGuid(TaskId) then
            Error(NoTestTaskErr);
#endif
    end;

    // The test app checks the loaded Core before inserting even the first synthetic record.
    internal procedure UsesTestScheduler(): Boolean
    begin
#if BJF_ISOLATED_SCHEDULER
        exit(true);
#else
        exit(false);
#endif
    end;

    // The test app must recognise the event against either build. Production deliberately never raises it.
#pragma warning disable AA0228
    [InternalEvent(false)]
    local procedure OnCreateTestTask(var TaskId: Guid; RunnerId: Integer; FailureId: Integer; IsReady: Boolean; Company: Text; NotBefore: DateTime; BufferId: RecordId)
    begin
    end;

    [InternalEvent(false)]
    local procedure OnTestTaskAccepted(TaskId: Guid)
    begin
    end;
#pragma warning restore AA0228

    /// <summary>
    /// Failure handler — called by the platform when the Scheduled Task Runner fails.
    /// </summary>
    trigger OnRun()
    begin
        this.HandleTaskFailure(Rec, GetLastErrorText());
    end;

    [CommitBehavior(CommitBehavior::Ignore)]
    local procedure HandleTaskFailure(var PrintBuffer: Record "BJF Print Buffer"; ErrorMessage: Text)
    begin
        PrintBuffer.Validate(Status, Enum::"BJF Print Buffer Status"::Failed);
        PrintBuffer.Validate("Error Message", CopyStr(ErrorMessage, 1, MaxStrLen(PrintBuffer."Error Message")));
        PrintBuffer.Modify(false);

        // Isolated events run normally during posting. Only trusted persistence belongs
        // outside the try scope, before any fallible observer can change the error.
        this.OnTaskFailureStored(PrintBuffer);
        if not this.TryNotifyTaskFailed(PrintBuffer) then
            ClearLastError();
    end;

    // Table modification events also fire for rendering failures handled by the runner.
    [InternalEvent(false)]
    local procedure OnTaskFailureStored(PrintBuffer: Record "BJF Print Buffer")
    begin
    end;

    [TryFunction]
    local procedure TryNotifyTaskFailed(PrintBuffer: Record "BJF Print Buffer")
    begin
        this.OnScheduleTaskFailed(PrintBuffer);
    end;

    /// <summary>
    /// Read-only notification after task scheduling or execution fails. Subscribers must not write or commit.
    /// </summary>
    /// <param name="Rec">The print buffer record that failed.</param>
    [IntegrationEvent(false, false, true)]
    local procedure OnScheduleTaskFailed(var Rec: Record "BJF Print Buffer")
    begin
    end;
}
