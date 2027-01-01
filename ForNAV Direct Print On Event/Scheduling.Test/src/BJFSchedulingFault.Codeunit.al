namespace BradFullwood.ForNAV.Tests;

using BradFullwood.ForNAV.Core;

// TaskScheduler has no rejection stub. Bind only for the insertion under test.
codeunit 77609 "BJF Scheduling Fault"
{
    Access = Internal;
    EventSubscriberInstance = Manual;
    InherentPermissions = x;

    var
        RequestedBufferId: RecordId;
        Rejection: Text;
        FailNotification: Boolean;
        Notifications: Integer;
        ObservedError: Text;

    internal procedure Reject(MessageText: Text; ThrowOnNotification: Boolean)
    begin
        this.Rejection := MessageText;
        this.FailNotification := ThrowOnNotification;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"BJF Task Scheduling", OnCreateTestTask, '', false, false)]
    local procedure "BJF Task Scheduling_OnCreateTestTask"(var TaskId: Guid; RunnerId: Integer; FailureId: Integer; IsReady: Boolean; Company: Text; NotBefore: DateTime; BufferId: RecordId)
    var
        InjectedErr: Label '%1', Locked = true, Comment = '%1 = synthetic scheduling error';
        InvalidTaskErr: Label 'Unexpected runner, failure handler, ready state, company or delay.';
    begin
        if (RunnerId <> Codeunit::"BJF Scheduled Task Runner") or (FailureId <> Codeunit::"BJF Task Scheduling") or
           not IsReady or (Company <> CompanyName()) or (NotBefore = 0DT) then
            Error(InvalidTaskErr);
        if this.Rejection <> '' then
            Error(InjectedErr, this.Rejection);

        this.RequestedBufferId := BufferId;
        TaskId := CreateGuid();
    end;

    // Keep the actual RecordId supplied to the scheduler, including any mapping mistake.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"BJF Task Scheduling", OnTestTaskAccepted, '', false, false)]
    local procedure "BJF Task Scheduling_OnTestTaskAccepted"(TaskId: Guid)
    var
        TestTask: Record "BJF Test Task";
    begin
        TestTask.Validate(ID, TaskId);
        TestTask.Validate("Buffer ID", this.RequestedBufferId);
        TestTask.Insert(false);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"BJF Task Scheduling", OnScheduleTaskFailed, '', false, false)]
    local procedure "BJF Task Scheduling_OnScheduleTaskFailed"(var Rec: Record "BJF Print Buffer")
    var
        ObserverErr: Label 'Synthetic notification error.';
    begin
        this.Notifications += 1;
        this.ObservedError := Rec."Error Message";
        ClearLastError();
        if this.FailNotification then
            Error(ObserverErr);
    end;

    internal procedure AssertNotification(ExpectedError: Text)
    var
        NotificationErr: Label 'Expected one failure event with the stored scheduling error.';
    begin
        if (this.Notifications <> 1) or (this.ObservedError <> ExpectedError) then
            Error(NotificationErr);
    end;
}
