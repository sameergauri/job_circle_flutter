// ignore_for_file: constant_identifier_names
// ignore_for_file: todo

import 'package:flutter/foundation.dart';

class GlobalConstants {
  static final spaceMatch = RegExp(r"^[A-Z][a-z]+\s[A-Z][a-z]+$");
  static const API_Host_one = !kIsWeb
      ? //TODO:: For App
        // ec2
        // "ec2-13-200-109-136.ap-south-1.compute.amazonaws.com:9090"
        // local
        // "192.168.1.103:8081"
        "192.168.1.103:9090"
      // "10.176.62.183:9090"
      //TODO:: For Website......
      : "api.jobcircle.co.in";
  static const Image_url = "https://s3.ap-south-1.amazonaws.com/job-circle-2/";

  // TODO:: CustomApiUrl
  //
  // For Website.....
  static const _baseurl = kIsWeb
      ? "https://$API_Host_one"
      : "http://$API_Host_one";
  // For App
  // static const _baseurl = "http://$API_Host_one";
  //
  //
  // TODO:: Business ATS
  //
  static const fetchBusinessATSData =
      '$_baseurl/api/v1/jobseeker/ats-data?userId=';
  static const updateatsurl = "$_baseurl/leads/v1/updateLeads?id=";
  static const extract_cv_for_screening =
      "$_baseurl/api/v1/recommendations/cv-screen/extract";
  static const get_reccomended_job_for_screening =
      "$_baseurl/api/v1/recommendations/cv-screen/recommend";
  static const get_list_of_active_jobs =
      "$_baseurl/api/v1/recommendations/active-jobs";
  static const recompute_user_jobs =
      '$_baseurl/api/v1/recommendations/recompute/user/';
  //
  //
  //
  // TODO:: email & mobile verification and validation
  static const emailOTPUrl = '$_baseurl/api/v1/auth/email/send-otp';
  static const verifyEmailUrl = '$_baseurl/api/v1/auth/email/verify-otp';
  static const mobileOTPUrl = '$_baseurl/api/v1/auth/email/send-mobile-otp';
  static const verifyMobileUrl =
      '$_baseurl/api/v1/auth/email/verify-mobile-otp';
  // Silent access-token refresh (used when a protected call gets a 401).
  static const authRefreshUrl = '$_baseurl/api/v1/auth/refresh';
  //
  //
  // TODO:: Business Api's
  //
  static const fetchcompanyForHome =
      '$_baseurl/api/v1/jobseeker/company/my-companies?userId=';
  static const createcompanyForHome =
      '$_baseurl/api/v1/jobseeker/company?userId=';
  static const fetchApproveCompany =
      '$_baseurl/api/v1/jobseeker/company/approved';
  static const jobPostApiUrl = '$_baseurl/api/v1/jobseeker/jobs';
  static const jobUpdateApiUrl = '$_baseurl/api/v1/jobseeker/jobs/';
  static const company_member_url =
      '$_baseurl/api/v1/jobseeker/company/membership-summary?userId=';
  //
  //
  // TODO:: DigiLocker
  static const FetchDigiLocker_verificationStatus =
      '$_baseurl/api/v1/digilocker/status/';
  static const deleteDigiLocker_verificationStatus =
      '$_baseurl/api/v1/digilocker/delete/';
  static const DigiLocker_verificationStatus = '$_baseurl/api/v1/users/';
  static const facecomparison_url = '$_baseurl/api/v1/digilocker/compare-faces';
  static const digilocker_auth_url =
      '$_baseurl/api/v1/digilocker/auth-url?userId=';
  static const authenticate_digilocker_url =
      'https://api.jobcircle.co.in/api/v1/digilocker/auth-url?userId=';
  //
  //
  // TODO:: Generate responsibility & Summary using ai
  //
  static const generateResponsibilityUsingAiUrl =
      '$_baseurl/jobs/v1/generateJobResponsibilityUsingGPT';
  static const genereteSummaryUsingAI =
      '$_baseurl/api/v1/users/generateProfileSummery?userId=';
  static const generateSummaryUsingAiUrl =
      '$_baseurl/jobs/v1/generateJobSummary';
  static const generateSkillUsingAiUrl =
      '$_baseurl/jobs/v1/generateSkillsUsingGPT';
  static const rankSkillUsingGPT = '$_baseurl/jobs/v1/rankSkillsUsingGPT';
  //
  //
  //TODO:: Parse resume
  //
  static const parsecvurl = '$_baseurl/api/v1/cv/gpt4o-mini/parse';
  static const onboardingparsecvurl =
      '$_baseurl/api/v1/cv/gpt4o-mini/parse/user/onboard'; // basic version
  static const onboardingparsecvProurl =
      '$_baseurl/api/v1/cv/gpt4o-mini/parse/user/onboard/pro'; // pro version
  static const referAndAddResumeParseUrl = '$_baseurl/api/v1/cv/parseForLeads';
  //
  //
  //TODO:: OTP
  //
  static const generateOtp = "$_baseurl/api/otp/v1/generate?mobile=";
  static const validateOtp = "$_baseurl/api/otp/v1/validate";
  //
  //
  // TODO:: clear cache
  //
  static const cacheclearurl = "$_baseurl/api/v1/cache/clear";
  //
  //
  // TODO:: version check
  //
  static const chechversionurl = "$_baseurl/version/v1/getVersionById?id=1";
  //
  //
  // TODO:: jobs
  //
  static const _jobbaseUrl = '$_baseurl/api/jobs/v1';
  static const getAllJobsUrl = '$_jobbaseUrl/getAllJobs';
  static const getJobDetailUrl = '$_jobbaseUrl/getJobDetailsByJobId?';
  static const recomendedJobUrl = '$_baseurl/api/v1/recommendations/users/';
  static const fetchbusinessJobDetailUrl = '$_baseurl/api/v1/jobseeker/jobs/';
  static const closeJob = "$_baseurl/api/jobs/v1/closed?id=";
  static const fetchNewRecmendJob = "$_baseurl/api/v1/recommendations/jobs";
  static const checkAISettig =
      "$_baseurl/api/v1/recommendations/admin/ai-settings";
  //
  //
  //TODO:: Lead
  //
  static const refercvUrl =
      '$_baseurl/leads/v1/referJobWithNewApproach?referralId=';
  static const applyUrl = '$_baseurl/leads/v1/applyJobWithNewApproach';
  static const getAppliedJobDataUrl =
      '$_baseurl/leads/v1/getAtsDataAppliedJobs?userId=';
  static const getReferalJobDataUrl =
      '$_baseurl/leads/v1/getAtsDataReferralJobs?userId=';
  static const fetchjoinersdataurl =
      '$_baseurl/leads/v1/getRefrralsCandidates?referralId=';
  static const fetchinvoiceurl =
      '$_baseurl/leads/v1/getFreelancerInvoiceDetails?referralId=';
  static const submitinvoiceurl = '$_baseurl/leads/v1/createFreelancerInvoice';
  //
  //
  // TODO:: bank
  //
  static const postbankdetailurl = '$_baseurl/bankDetails/v1/saveBankDetails';
  static const fetchbankdetailurl =
      '$_baseurl/bankDetails/v1/getBankingDetailsOfUserByUserId?uid=';
  //
  //
  // TODO:: User
  //
  static const getUserDetailUsinguid = '$_baseurl/api/v1/users/';
  static const postAndUpdateUser = '$_baseurl/api/v1/users/save?token=';
  static const deletUserExpEduCerPro = '$_baseurl/users/v1/deleteById?id=';
  //
  //
  // TODO:: Fiile upload
  //
  static const fileuploadurl = "$_baseurl/api/files/v1/multiUpload";
  //
  //
  // TODO:: Master data
  //
  static const getsuggestionulr = "$_baseurl/master/v1/getByGroup?groupName=";
  static const fetchmasterdatasuggestionurl =
      "$_baseurl/api/master/v1/getMasterDataByGroupName?groupNmae=";
  //
  //
  // TODO:: company
  //
  static const fetchcompanydataurl =
      "$_baseurl/company/v1/all?pageNumber=1&pageSize=10000";
  static const fetchBankList =
      '$_baseurl/company/v1/allBank?pageNumber=1&pageSize=10000';
  //
  //
  // TODO:: fav job
  //
  static const savefavjob = "$_baseurl/favjob/v1/";
  //
  //
  // TODO:: career preference
  // static const careerpreferenceurl =
  static const savejobpreference = '$_baseurl/api/v1/job-preferences/create';
  static const updatejobpreference = '$_baseurl/api/v1/job-preferences/update';
  static const getjobpreferencebyuserid =
      '$_baseurl/api/v1/job-preferences/getByUserId/';
  static const deletejobpreferencebyid =
      '$_baseurl/api/v1/job-preferences/delete/';
  // fetch data for textfield...
  static const getIndustry =
      '$_baseurl/api/v1/recommendations/getIndustryDropdown';
  static const getIndustryDropdownWithFallback =
      '$_baseurl/api/v1/recommendations/getIndustryDropdownWithFallback';
  static const getJobrole =
      '$_baseurl/api/v1/recommendations/getJobRolesDropdown';
  static const getJobRolesDropdownWithFallback =
      '$_baseurl/api/v1/recommendations/getJobRolesDropdownWithFallback';
  static const getWorkMode =
      '$_baseurl/api/v1/recommendations/getWorkTypeDropdown';
  static const getShiftTime =
      '$_baseurl/api/v1/recommendations/getShiftTypeDropdown';
  static const getLocation =
      '$_baseurl/api/v1/recommendations/getLocationDropdown';
  static const getFunctionalArea =
      '$_baseurl/api/v1/recommendations/getFunctionalAreaDropdown';
  static const getFunctionalAreaDropdownWithFallback =
      '$_baseurl/api/v1/recommendations/getFunctionalAreaDropdownWithFallback';
  static const getSkillsDropdownWithFallback =
      '$_baseurl/api/v1/recommendations/getSkillsDropdownWithFallback';
  //
  //
  // TODO:: Job share option api.
  static const sharejob = '$_baseurl/api/jobs/share';
  static const validatesharejob = '$_baseurl/api/jobs/share/validate/';
  //
  //
  //  TODO:: faq..
  //
  static const faqurl = '$_baseurl/api/faq';

  // TODO:: question fetch for suggestion
  //
  static const questionfetchforsuggestion =
      "$_baseurl/api/question-bank/v1/getAll?employeeId=";
  static const getMasterQuestionForScreening =
      "$_baseurl/api/master-screening-question/v1/getAll";
  //
  //
  // TODO:: Integrated Chat (REST + STOMP over WebSocket)
  // Placeholder paths until the backend's real endpoints are confirmed —
  // swap these for the actual paths once /ws-chat etc. are live.
  //
  static const _wsBaseUrl = "wss://api.jobcircle.co.in";
  //static const _socketUrl = 'api.jobcircle.co.in';
  // STOMP endpoint the backend exposes the chat socket on.
  static const integratedChatWsUrl = '$_wsBaseUrl/ws-chat';

  // Some backend mediaUrls come back relative to this host (e.g.
  // "/api/v1/chat/files/1/xyz.jpg") instead of an absolute URL — needed to
  // resolve them for display/download.
  static const integratedChatMediaHostUrl = _baseurl;
  static const _integratedChatBaseUrl = '$_baseurl/api/v1/chat';
  static const integratedChatConversationsUrl =
      '$_integratedChatBaseUrl/conversations';
  static const integratedChatDirectConversationUrl =
      '$_integratedChatBaseUrl/conversations/direct';
  // Append "<conversationId>/messages" / "<conversationId>/read".
  static const integratedChatConversationUrl =
      '$_integratedChatBaseUrl/conversations/';
  // Append "<userId>/presence".
  static const integratedChatUserPresenceUrl = '$_integratedChatBaseUrl/users/';

  // ---- Contact sync & chat requests ----
  // POST body: { "phones": [...] }.
  static const integratedChatContactsSyncUrl =
      '$_integratedChatBaseUrl/contacts/sync';
  // POST body: { "receiverId": ... }.
  static const integratedChatRequestsUrl = '$_integratedChatBaseUrl/requests';
  // GET, append "?page=&size=".
  static const integratedChatIncomingRequestsUrl =
      '$_integratedChatBaseUrl/requests/incoming';
  // Append "<requestId>/respond".
  static const integratedChatRequestUrl = '$_integratedChatBaseUrl/requests/';

  // ---- Chat V2: edit/delete messages, favorite/pin conversations ----
  // Append "<messageId>" — PATCH to edit, DELETE (+ "?forEveryone=") to delete.
  static const integratedChatMessageUrl = '$_integratedChatBaseUrl/messages/';
  // Append "<conversationId>/favorite" or "<conversationId>/pin" to
  // integratedChatConversationUrl for those PATCH calls.

  // ---- Message pinning (shared across all conversation participants,
  // max 4 active pins per conversation — separate from the 3-pinned-chats
  // conversation pin above). Append "<messageId>/pin" to
  // integratedChatMessageUrl for POST (pin/unpin) and DELETE (unpin).
  // Append "<conversationId>/messages/pinned" to
  // integratedChatConversationUrl for the GET listing.

  // ---- Clear chat (messages only — conversation stays in the inbox) ----
  // Append "<conversationId>/clear" to integratedChatConversationUrl for
  // this POST call.

  // ---- Message reactions (shared across conversation participants, one
  // reaction per user per message) ----
  // Append "<messageId>/reactions" to integratedChatMessageUrl —
  // POST body {"emoji": "👍"} to react/toggle/update, DELETE to remove.

  // ---- Starred messages ----
  // POST body: { "messageIds": [...], "starred": true|false }.
  static const integratedChatStarMessagesUrl =
      '$_integratedChatBaseUrl/messages/star';
  // GET, append "?page=&size=&q=&conversationId="; DELETE (+ "?conversationId=")
  // to unstar all.
  static const integratedChatStarredMessagesUrl =
      '$_integratedChatBaseUrl/messages/starred';

  // ---- Quick replies ----
  // GET, append "?q=" to search. POST to create.
  static const integratedChatQuickRepliesUrl =
      '$_integratedChatBaseUrl/quick-replies';
  // Append "<id>" — PATCH to update, DELETE to delete.
  static const integratedChatQuickReplyUrl =
      '$_integratedChatBaseUrl/quick-replies/';

  // ---- Custom chat labels (lists) ----
  // GET to list (ordered sortOrder ASC, createdAt ASC, id ASC), POST to create.
  static const integratedChatLabelsUrl = '$_integratedChatBaseUrl/labels';
  // Append "<labelId>" — DELETE to delete.
  static const integratedChatLabelUrl = '$_integratedChatBaseUrl/labels/';
  // PUT body: { "conversationIds": [...], "addLabelIds": [...], "removeLabelIds": [...] }.
  static const integratedChatLabelAssignmentsUrl =
      '$_integratedChatBaseUrl/labels/assignments';
  // Append "<conversationId>/labels" to integratedChatConversationUrl —
  // PUT body: { "labelIds": [...] } (exact set for that one conversation).
  // PUT body: { "labelIds": [...] } — all of the user's custom label ids,
  // each once, in the new order (index 0 = sortOrder 0).
  static const integratedChatLabelsReorderUrl =
      '$_integratedChatBaseUrl/labels/reorder';

  // ---- Connect by phone (Job Detail page's Chat button) ----
  // POST body: { "phone": "...", "message": "..." (optional, max 500 chars) }.
  static const integratedChatConnectByPhoneUrl =
      '$_integratedChatBaseUrl/connect-by-phone';

  // ---- Disconnect / reconnect (Connections tab) ----
  // Append "<targetUserId>/disconnect" — POST, no body.
  static const integratedChatConnectionsUrl =
      '$_integratedChatBaseUrl/connections';

  // ---- Unified connections overview (Connection / Recieved Req / Sent Req
  // tabs, and ChatRequestsScreen) ----
  // GET with query params: tab (ALL|CONNECTIONS|RECEIVED|SENT), q, page, size.
  static const integratedChatConnectionsOverviewUrl =
      '$integratedChatConnectionsUrl/overview';
}
