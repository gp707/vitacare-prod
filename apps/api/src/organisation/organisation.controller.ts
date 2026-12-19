import { Body, Controller, Delete, Get, HttpCode, HttpStatus, Param, Patch, Post, Put, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { UserRole, Validation } from '@vitacare/shared-constants';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import { ClientIp } from '../common/decorators/client-ip.decorator';
import { JwtPayload } from '../common/interfaces/jwt-payload.interface';
import { OrganisationService } from './organisation.service';
import { OrganisationRequirementsService } from './organisation-requirements.service';
import { CreateOrganisationRequirementDto } from './dto/create-organisation-requirement.dto';
import { UpdateMyOrganisationRequirementDto } from './dto/update-my-organisation-requirement.dto';
import { DecideApplicationDto } from '../jobs/dto/decide-application.dto';
import { SetSalaryRangeDto } from './dto/set-salary-range.dto';
import { SetAgreementDto } from '../individual/dto/set-agreement.dto';
import { UpdatePhoneDto } from '../caregiver/dto/update-phone.dto';
import { UpdateCodeDto } from '../caregiver/dto/update-code.dto';
import { UpdateOrganisationProfileDto } from './dto/update-organisation-profile.dto';
import { UpdateFcmTokenDto } from '../caregiver/dto/update-fcm-token.dto';
import { DeleteAccountDto } from '../caregiver/dto/delete-account.dto';

@Controller('organisation')
@UseGuards(JwtAuthGuard, RolesGuard)
@Roles(UserRole.ORGANISATION)
export class OrganisationController {
  constructor(
    private readonly organisationService: OrganisationService,
    private readonly requirementsService: OrganisationRequirementsService,
  ) {}

  @Get('me')
  getMe(@CurrentUser() user: JwtPayload) {
    return this.organisationService.getMe(user.sub);
  }

  @Post('registration-document')
  @HttpCode(HttpStatus.OK)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: Validation.FILE_MAX_SIZE_BYTES } }))
  uploadRegistrationDocument(
    @CurrentUser() user: JwtPayload,
    @UploadedFile() file: Express.Multer.File | undefined,
    @ClientIp() ip: string | null,
  ) {
    return this.organisationService.uploadRegistrationDocument(user.sub, file, ip);
  }

  @Post('requirements')
  @HttpCode(HttpStatus.CREATED)
  createRequirement(
    @CurrentUser() user: JwtPayload,
    @Body() dto: CreateOrganisationRequirementDto,
    @ClientIp() ip: string | null,
  ) {
    return this.requirementsService.createRequirement(user.sub, dto, ip);
  }

  @Get('requirements')
  listRequirements(@CurrentUser() user: JwtPayload) {
    return this.requirementsService.listMyRequirements(user.sub);
  }

  @Patch('requirements/:id')
  @HttpCode(HttpStatus.OK)
  editRequirement(
    @CurrentUser() user: JwtPayload,
    @Param('id') id: string,
    @Body() dto: UpdateMyOrganisationRequirementDto,
    @ClientIp() ip: string | null,
  ) {
    return this.requirementsService.editRequirement(user.sub, id, dto, ip);
  }

  @Post('requirements/:id/cancel')
  @HttpCode(HttpStatus.OK)
  cancelRequirement(@CurrentUser() user: JwtPayload, @Param('id') id: string, @ClientIp() ip: string | null) {
    return this.requirementsService.cancelRequirement(user.sub, id, ip);
  }

  @Post('requirements/:id/reactivate')
  @HttpCode(HttpStatus.OK)
  reactivateRequirement(@CurrentUser() user: JwtPayload, @Param('id') id: string, @ClientIp() ip: string | null) {
    return this.requirementsService.reactivateRequirement(user.sub, id, ip);
  }

  /** Set or change the salary range — allowed at any time, even after applicants exist. */
  @Put('requirements/:id/salary-range')
  @HttpCode(HttpStatus.OK)
  setSalaryRange(
    @CurrentUser() user: JwtPayload,
    @Param('id') id: string,
    @Body() dto: SetSalaryRangeDto,
    @ClientIp() ip: string | null,
  ) {
    return this.requirementsService.setSalaryRange(user.sub, id, dto, ip);
  }

  /** The final salary and start date agreed with an accepted caregiver. */
  @Put('requirements/:requirementId/applications/:applicationId/agreement')
  @HttpCode(HttpStatus.OK)
  setAgreement(
    @CurrentUser() user: JwtPayload,
    @Param('requirementId') requirementId: string,
    @Param('applicationId') applicationId: string,
    @Body() dto: SetAgreementDto,
    @ClientIp() ip: string | null,
  ) {
    return this.requirementsService.setAgreement(user.sub, requirementId, applicationId, dto, ip);
  }

  @Get('requirements/:id/applications')
  listApplications(@CurrentUser() user: JwtPayload, @Param('id') id: string) {
    return this.requirementsService.getRequirementApplications(user.sub, id);
  }

  @Get('requirements/:requirementId/applications/:applicationId/profile')
  getApplicantProfile(
    @CurrentUser() user: JwtPayload,
    @Param('requirementId') requirementId: string,
    @Param('applicationId') applicationId: string,
  ) {
    return this.requirementsService.getApplicantProfile(user.sub, requirementId, applicationId);
  }

  @Patch('requirements/:requirementId/applications/:applicationId')
  @HttpCode(HttpStatus.OK)
  decideApplication(
    @CurrentUser() user: JwtPayload,
    @Param('requirementId') requirementId: string,
    @Param('applicationId') applicationId: string,
    @Body() dto: DecideApplicationDto,
    @ClientIp() ip: string | null,
  ) {
    return this.requirementsService.decideMyApplication(user.sub, requirementId, applicationId, dto, ip);
  }

  @Patch('profile')
  @HttpCode(HttpStatus.OK)
  updateProfile(
    @CurrentUser() user: JwtPayload,
    @Body() dto: UpdateOrganisationProfileDto,
    @ClientIp() ip: string | null,
  ) {
    return this.organisationService.updateProfile(user.sub, dto, ip);
  }

  @Patch('profile/phone')
  @HttpCode(HttpStatus.OK)
  updatePhone(@CurrentUser() user: JwtPayload, @Body() dto: UpdatePhoneDto, @ClientIp() ip: string | null) {
    return this.organisationService.updatePhone(user.sub, dto, ip);
  }

  @Patch('profile/code')
  @HttpCode(HttpStatus.OK)
  updateCode(@CurrentUser() user: JwtPayload, @Body() dto: UpdateCodeDto, @ClientIp() ip: string | null) {
    return this.organisationService.updateCode(user.sub, dto, ip);
  }

  @Delete('account')
  @HttpCode(HttpStatus.OK)
  deleteAccount(@CurrentUser() user: JwtPayload, @Body() dto: DeleteAccountDto, @ClientIp() ip: string | null) {
    return this.organisationService.deleteAccount(user.sub, dto, ip);
  }

  @Put('profile/fcm-token')
  @HttpCode(HttpStatus.OK)
  updateFcmToken(@CurrentUser() user: JwtPayload, @Body() dto: UpdateFcmTokenDto) {
    return this.organisationService.updateFcmToken(user.sub, dto);
  }

  @Delete('profile/fcm-token')
  @HttpCode(HttpStatus.OK)
  removeFcmToken(@CurrentUser() user: JwtPayload, @Body() dto: UpdateFcmTokenDto) {
    return this.organisationService.removeFcmToken(user.sub, dto);
  }
}
